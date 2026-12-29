#include "wisp_discord_bridge.h"

#ifdef __APPLE__
#include <TargetConditionals.h>
#endif

#define DISCORDPP_IMPLEMENTATION
#include "discordpp.h"

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstring>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <utility>

namespace {

struct CallbackTable {
  WispDiscordStatusCallback status = nullptr;
  WispDiscordLogCallback log = nullptr;
  WispDiscordAuthCallback auth = nullptr;
  WispDiscordTokenCallback token = nullptr;
  WispDiscordResultCallback result = nullptr;
  WispDiscordTokenExpiredCallback token_expired = nullptr;
};

std::mutex g_state_mutex;
std::shared_ptr<discordpp::Client> g_client;
uint64_t g_client_id = 0;
CallbackTable g_callbacks;

std::atomic<bool> g_running{false};
std::atomic<bool> g_disposing{false};
std::atomic<bool> g_connected{false};
std::atomic<int32_t> g_active_burst_ticks{0};
std::mutex g_cv_mutex;
std::condition_variable g_cv;
std::thread g_worker_thread;

void wake_worker(int32_t burst_ticks = 20) {
  {
    std::lock_guard<std::mutex> cv_lock(g_cv_mutex);
    g_active_burst_ticks.store(burst_ticks, std::memory_order_release);
  }
  g_cv.notify_one();
}

char* dup_str(const std::string& s) {
  char* out = new char[s.size() + 1];
  std::memcpy(out, s.data(), s.size());
  out[s.size()] = '\0';
  return out;
}

void free_str(char* p) {
  delete[] p;
}

bool has_non_empty(const char* s) {
  return s != nullptr && s[0] != '\0';
}

CallbackTable snapshot_callbacks() {
  std::lock_guard<std::mutex> lock(g_state_mutex);
  if (g_disposing.load(std::memory_order_acquire)) {
    return {};
  }
  return g_callbacks;
}

std::shared_ptr<discordpp::Client> snapshot_client(uint64_t* out_client_id = nullptr) {
  std::lock_guard<std::mutex> lock(g_state_mutex);
  if (g_disposing.load(std::memory_order_acquire)) {
    return nullptr;
  }
  if (out_client_id != nullptr) {
    *out_client_id = g_client_id;
  }
  return g_client;
}

void emit_result_error(
    int64_t request_id,
    int32_t error_type,
    const std::string& message) {
  auto cbs = snapshot_callbacks();
  if (cbs.result == nullptr) return;
  auto* evt = new WispDiscordResultEvent{
      request_id,
      false,
      error_type,
      dup_str(message),
  };
  cbs.result(evt);
}

void emit_token_error(
    int64_t request_id,
    int32_t error_type,
    const std::string& message) {
  auto cbs = snapshot_callbacks();
  if (cbs.token == nullptr) return;
  auto* evt = new WispDiscordTokenEvent{
      request_id,
      false,
      error_type,
      dup_str(""),
      dup_str(""),
      0,
      0,
      dup_str(""),
      dup_str(message),
  };
  cbs.token(evt);
}

void emit_auth_error(
    int64_t request_id,
    int32_t error_type,
    const std::string& message) {
  auto cbs = snapshot_callbacks();
  if (cbs.auth == nullptr) return;
  auto* evt = new WispDiscordAuthEvent{
      request_id,
      false,
      error_type,
      dup_str(""),
      dup_str(""),
      dup_str(""),
      dup_str(message),
  };
  cbs.auth(evt);
}

std::string format_client_error(const discordpp::ClientResult& res) {
  std::string msg = res.Error();
  if (!res.ResponseBody().empty()) {
    if (!msg.empty()) msg += " ";
    msg += res.ResponseBody();
  }
  return msg;
}

void worker_loop() {
  while (g_running.load(std::memory_order_acquire)) {
    discordpp::RunCallbacks();

    int32_t burst = g_active_burst_ticks.load(std::memory_order_acquire);
    int wait_ms;
    if (burst > 0) {
      g_active_burst_ticks.fetch_sub(1, std::memory_order_acq_rel);
      wait_ms = 30;
    } else if (g_connected.load(std::memory_order_acquire)) {
      wait_ms = 200;
    } else {
      wait_ms = 500;
    }

    std::unique_lock<std::mutex> lock(g_cv_mutex);
    g_cv.wait_for(lock, std::chrono::milliseconds(wait_ms), []() {
      return !g_running.load(std::memory_order_acquire) ||
             g_active_burst_ticks.load(std::memory_order_acquire) > 0;
    });
  }
}

}  // namespace

extern "C" {

WISP_EXPORT bool wisp_discord_init(uint64_t client_id) {
  if (client_id == 0) {
    return false;
  }

  // Cleanly tear down any prior instance before reinitializing.
  wisp_discord_dispose();

  std::lock_guard<std::mutex> lock(g_state_mutex);
  g_disposing.store(false, std::memory_order_release);
  g_client_id = client_id;

  auto client = std::make_shared<discordpp::Client>();
  client->SetApplicationId(client_id);
#if defined(__APPLE__) && TARGET_OS_IPHONE
  client->SetEngineManagedAudioSession(true);
#endif

  client->AddLogCallback(
      [](std::string message, discordpp::LoggingSeverity severity) {
        auto cbs = snapshot_callbacks();
        if (cbs.log == nullptr) return;
        auto* evt = new WispDiscordLogEvent{
            static_cast<int32_t>(severity),
            dup_str(message),
        };
        cbs.log(evt);
      },
      discordpp::LoggingSeverity::Info);

  client->SetStatusChangedCallback(
      [](discordpp::Client::Status status,
         discordpp::Client::Error error,
         int32_t error_detail) {
        g_connected.store(
            status == discordpp::Client::Status::Ready,
            std::memory_order_release);
        auto cbs = snapshot_callbacks();
        if (cbs.status == nullptr) return;
        cbs.status(
            static_cast<int32_t>(status),
            static_cast<int32_t>(error),
            error_detail);
      });

  client->SetTokenExpirationCallback([]() {
    auto cbs = snapshot_callbacks();
    if (cbs.token_expired == nullptr) return;
    cbs.token_expired();
  });

  g_client = std::move(client);
  g_running.store(true, std::memory_order_release);
  g_worker_thread = std::thread(worker_loop);

  return true;
}

WISP_EXPORT void wisp_discord_register_callbacks(
    WispDiscordStatusCallback status_cb,
    WispDiscordLogCallback log_cb,
    WispDiscordAuthCallback auth_cb,
    WispDiscordTokenCallback token_cb,
    WispDiscordResultCallback result_cb,
    WispDiscordTokenExpiredCallback token_expired_cb) {
  std::lock_guard<std::mutex> lock(g_state_mutex);
  g_callbacks.status = status_cb;
  g_callbacks.log = log_cb;
  g_callbacks.auth = auth_cb;
  g_callbacks.token = token_cb;
  g_callbacks.result = result_cb;
  g_callbacks.token_expired = token_expired_cb;
}

WISP_EXPORT void wisp_discord_dispose(void) {
  std::shared_ptr<discordpp::Client> client_to_drop;
  std::thread thread_to_join;

  {
    std::lock_guard<std::mutex> lock(g_state_mutex);
    g_disposing.store(true, std::memory_order_release);
    g_callbacks = {};
    client_to_drop = std::move(g_client);
    g_client_id = 0;
  }

  if (client_to_drop) {
    client_to_drop->ClearRichPresence();
    client_to_drop->Disconnect();
  }

  {
    std::lock_guard<std::mutex> cv_lock(g_cv_mutex);
    g_running.store(false, std::memory_order_release);
  }
  g_cv.notify_all();

  if (g_worker_thread.joinable()) {
    if (g_worker_thread.get_id() != std::this_thread::get_id()) {
      g_worker_thread.join();
    } else {
      g_worker_thread.detach();
    }
  }

  client_to_drop.reset();
}

WISP_EXPORT void wisp_discord_authorize(
    int64_t request_id,
    const char* scopes_override) {
  uint64_t client_id = 0;
  auto client = snapshot_client(&client_id);
  if (!client) {
    emit_auth_error(
        request_id,
        static_cast<int32_t>(discordpp::ErrorType::ClientNotReady),
        "Discord client is not initialized.");
    return;
  }

  auto verifier = client->CreateAuthorizationCodeVerifier();
  std::string verifier_str = verifier.Verifier();

  discordpp::AuthorizationArgs args;
  args.SetClientId(client_id);
  args.SetScopes(has_non_empty(scopes_override)
                     ? std::string(scopes_override)
                     : discordpp::Client::GetDefaultPresenceScopes());
  args.SetCodeChallenge(verifier.Challenge());

  client->Authorize(
      std::move(args),
      [request_id, verifier_str = std::move(verifier_str)](
          discordpp::ClientResult result,
          std::string code,
          std::string redirect_uri) {
        auto cbs = snapshot_callbacks();
        if (cbs.auth == nullptr) return;
        auto* evt = new WispDiscordAuthEvent{
            request_id,
            result.Successful(),
            static_cast<int32_t>(result.Type()),
            dup_str(code),
            dup_str(verifier_str),
            dup_str(redirect_uri),
            dup_str(result.Successful() ? "" : format_client_error(result)),
        };
        cbs.auth(evt);
      });
  wake_worker();
}

WISP_EXPORT void wisp_discord_abort_authorize(void) {
  auto client = snapshot_client();
  if (client) {
    client->AbortAuthorize();
  }
}

WISP_EXPORT void wisp_discord_get_token(
    int64_t request_id,
    const char* code,
    const char* code_verifier,
    const char* redirect_uri) {
  uint64_t client_id = 0;
  auto client = snapshot_client(&client_id);
  if (!client) {
    emit_token_error(
        request_id,
        static_cast<int32_t>(discordpp::ErrorType::ClientNotReady),
        "Discord client is not initialized.");
    return;
  }

  client->GetToken(
      client_id,
      code != nullptr ? code : "",
      code_verifier != nullptr ? code_verifier : "",
      redirect_uri != nullptr ? redirect_uri : "",
      [request_id](
          discordpp::ClientResult result,
          std::string access_token,
          std::string refresh_token,
          discordpp::AuthorizationTokenType token_type,
          int32_t expires_in,
          std::string scope) {
        auto cbs = snapshot_callbacks();
        if (cbs.token == nullptr) return;
        auto* evt = new WispDiscordTokenEvent{
            request_id,
            result.Successful(),
            static_cast<int32_t>(result.Type()),
            dup_str(access_token),
            dup_str(refresh_token),
            static_cast<int32_t>(token_type),
            expires_in,
            dup_str(scope),
            dup_str(result.Successful() ? "" : format_client_error(result)),
        };
        cbs.token(evt);
      });
  wake_worker();
}

WISP_EXPORT void wisp_discord_refresh_token(
    int64_t request_id,
    const char* refresh_token) {
  uint64_t client_id = 0;
  auto client = snapshot_client(&client_id);
  if (!client) {
    emit_token_error(
        request_id,
        static_cast<int32_t>(discordpp::ErrorType::ClientNotReady),
        "Discord client is not initialized.");
    return;
  }

  client->RefreshToken(
      client_id,
      refresh_token != nullptr ? refresh_token : "",
      [request_id](
          discordpp::ClientResult result,
          std::string access_token,
          std::string refresh_token_out,
          discordpp::AuthorizationTokenType token_type,
          int32_t expires_in,
          std::string scope) {
        auto cbs = snapshot_callbacks();
        if (cbs.token == nullptr) return;
        auto* evt = new WispDiscordTokenEvent{
            request_id,
            result.Successful(),
            static_cast<int32_t>(result.Type()),
            dup_str(access_token),
            dup_str(refresh_token_out),
            static_cast<int32_t>(token_type),
            expires_in,
            dup_str(scope),
            dup_str(result.Successful() ? "" : format_client_error(result)),
        };
        cbs.token(evt);
      });
  wake_worker();
}

WISP_EXPORT void wisp_discord_revoke_token(
    int64_t request_id,
    const char* token) {
  uint64_t client_id = 0;
  auto client = snapshot_client(&client_id);
  if (!client) {
    emit_result_error(
        request_id,
        static_cast<int32_t>(discordpp::ErrorType::ClientNotReady),
        "Discord client is not initialized.");
    return;
  }

  client->RevokeToken(
      client_id,
      token != nullptr ? token : "",
      [request_id](discordpp::ClientResult result) {
        auto cbs = snapshot_callbacks();
        if (cbs.result == nullptr) return;
        auto* evt = new WispDiscordResultEvent{
            request_id,
            result.Successful(),
            static_cast<int32_t>(result.Type()),
            dup_str(result.Successful() ? "" : format_client_error(result)),
        };
        cbs.result(evt);
      });
  wake_worker();
}

WISP_EXPORT void wisp_discord_update_token(
    int64_t request_id,
    int32_t token_type,
    const char* access_token) {
  auto client = snapshot_client();
  if (!client) {
    emit_result_error(
        request_id,
        static_cast<int32_t>(discordpp::ErrorType::ClientNotReady),
        "Discord client is not initialized.");
    return;
  }

  client->UpdateToken(
      static_cast<discordpp::AuthorizationTokenType>(token_type),
      access_token != nullptr ? access_token : "",
      [request_id](discordpp::ClientResult result) {
        auto cbs = snapshot_callbacks();
        if (cbs.result == nullptr) return;
        auto* evt = new WispDiscordResultEvent{
            request_id,
            result.Successful(),
            static_cast<int32_t>(result.Type()),
            dup_str(result.Successful() ? "" : format_client_error(result)),
        };
        cbs.result(evt);
      });
  wake_worker();
}

WISP_EXPORT void wisp_discord_connect(void) {
  auto client = snapshot_client();
  if (client) {
    client->Connect();
    wake_worker();
  }
}

WISP_EXPORT void wisp_discord_disconnect(void) {
  auto client = snapshot_client();
  if (client) {
    client->Disconnect();
    g_connected.store(false, std::memory_order_release);
    wake_worker(5);
  }
}

WISP_EXPORT bool wisp_discord_is_authenticated(void) {
  auto client = snapshot_client();
  return client ? client->IsAuthenticated() : false;
}

WISP_EXPORT void wisp_discord_set_activity(
    int64_t request_id,
    const WispDiscordActivity* act) {
  auto client = snapshot_client();
  if (!client) {
    emit_result_error(
        request_id,
        static_cast<int32_t>(discordpp::ErrorType::ClientNotReady),
        "Discord client is not initialized.");
    return;
  }
  if (act == nullptr) {
    emit_result_error(
        request_id,
        static_cast<int32_t>(discordpp::ErrorType::ValidationError),
        "Activity payload cannot be null.");
    return;
  }

  discordpp::Activity activity;
  activity.SetType(static_cast<discordpp::ActivityTypes>(act->type));

  if (act->status_display_type >= 0) {
    activity.SetStatusDisplayType(
        static_cast<discordpp::StatusDisplayTypes>(act->status_display_type));
  }
  if (has_non_empty(act->details)) {
    activity.SetDetails(std::string(act->details));
  }
  if (has_non_empty(act->details_url)) {
    activity.SetDetailsUrl(std::string(act->details_url));
  }
  if (has_non_empty(act->state)) {
    activity.SetState(std::string(act->state));
  }
  if (has_non_empty(act->state_url)) {
    activity.SetStateUrl(std::string(act->state_url));
  }

  if (act->start_timestamp > 0 || act->end_timestamp > 0) {
    discordpp::ActivityTimestamps timestamps;
    if (act->start_timestamp > 0) {
      timestamps.SetStart(static_cast<uint64_t>(act->start_timestamp));
    }
    if (act->end_timestamp > 0) {
      timestamps.SetEnd(static_cast<uint64_t>(act->end_timestamp));
    }
    activity.SetTimestamps(std::move(timestamps));
  }

  if (has_non_empty(act->large_image) || has_non_empty(act->large_text) ||
      has_non_empty(act->small_image) || has_non_empty(act->small_text)) {
    discordpp::ActivityAssets assets;
    if (has_non_empty(act->large_image)) {
      assets.SetLargeImage(std::string(act->large_image));
    }
    if (has_non_empty(act->large_text)) {
      assets.SetLargeText(std::string(act->large_text));
    }
    if (has_non_empty(act->small_image)) {
      assets.SetSmallImage(std::string(act->small_image));
    }
    if (has_non_empty(act->small_text)) {
      assets.SetSmallText(std::string(act->small_text));
    }
    activity.SetAssets(std::move(assets));
  }

  if (has_non_empty(act->button1_label) && has_non_empty(act->button1_url)) {
    discordpp::ActivityButton b1;
    b1.SetLabel(std::string(act->button1_label));
    b1.SetUrl(std::string(act->button1_url));
    activity.AddButton(std::move(b1));
  }
  if (has_non_empty(act->button2_label) && has_non_empty(act->button2_url)) {
    discordpp::ActivityButton b2;
    b2.SetLabel(std::string(act->button2_label));
    b2.SetUrl(std::string(act->button2_url));
    activity.AddButton(std::move(b2));
  }

  if (act->supported_platforms > 0) {
    activity.SetSupportedPlatforms(
        static_cast<discordpp::ActivityGamePlatforms>(act->supported_platforms));
  }

  client->UpdateRichPresence(
      std::move(activity),
      [request_id](discordpp::ClientResult result) {
        auto cbs = snapshot_callbacks();
        if (cbs.result == nullptr) return;
        auto* evt = new WispDiscordResultEvent{
            request_id,
            result.Successful(),
            static_cast<int32_t>(result.Type()),
            dup_str(result.Successful() ? "" : format_client_error(result)),
        };
        cbs.result(evt);
      });
  wake_worker(10);
}

WISP_EXPORT void wisp_discord_clear_activity(void) {
  auto client = snapshot_client();
  if (client) {
    client->ClearRichPresence();
    wake_worker(5);
  }
}

WISP_EXPORT WispDiscordUser* wisp_discord_get_current_user(void) {
  auto client = snapshot_client();
  if (!client) {
    return nullptr;
  }

  std::optional<discordpp::UserHandle> user_opt = client->GetCurrentUserV2();
  if (!user_opt.has_value() || !(*user_opt)) {
    return nullptr;
  }

  const auto& user = *user_opt;
  auto* out = new WispDiscordUser{
      user.Id(),
      dup_str(user.Username()),
      dup_str(user.DisplayName()),
      dup_str(user.GlobalName().value_or("")),
      dup_str(user.AvatarUrl(
          discordpp::UserHandle::AvatarType::Webp,
          discordpp::UserHandle::AvatarType::Png)),
  };
  return out;
}

WISP_EXPORT void wisp_discord_free_log_event(WispDiscordLogEvent* event) {
  if (event == nullptr) return;
  free_str(event->message);
  delete event;
}

WISP_EXPORT void wisp_discord_free_auth_event(WispDiscordAuthEvent* event) {
  if (event == nullptr) return;
  free_str(event->code);
  free_str(event->code_verifier);
  free_str(event->redirect_uri);
  free_str(event->error_msg);
  delete event;
}

WISP_EXPORT void wisp_discord_free_token_event(WispDiscordTokenEvent* event) {
  if (event == nullptr) return;
  free_str(event->access_token);
  free_str(event->refresh_token);
  free_str(event->scope);
  free_str(event->error_msg);
  delete event;
}

WISP_EXPORT void wisp_discord_free_result_event(WispDiscordResultEvent* event) {
  if (event == nullptr) return;
  free_str(event->error_msg);
  delete event;
}

WISP_EXPORT void wisp_discord_free_user(WispDiscordUser* user) {
  if (user == nullptr) return;
  free_str(user->username);
  free_str(user->display_name);
  free_str(user->global_name);
  free_str(user->avatar_url);
  delete user;
}

}  // extern "C"

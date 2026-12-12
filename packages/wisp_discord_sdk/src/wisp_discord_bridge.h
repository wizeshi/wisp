#pragma once

#include <stdbool.h>
#include <stdint.h>

#if defined(_WIN32)
#define WISP_EXPORT __declspec(dllexport)
#else
#define WISP_EXPORT __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
  int32_t type;                 // Discord_ActivityTypes (0 = Playing, 2 = Listening, ...)
  int32_t status_display_type;  // -1 = unset, 0 = Name, 1 = State, 2 = Details
  const char* details;          // Track title
  const char* details_url;      // Optional URL
  const char* state;            // Artist(s)
  const char* state_url;        // Optional URL
  int64_t start_timestamp;      // Epoch ms (0 = unset)
  int64_t end_timestamp;        // Epoch ms (0 = unset)
  const char* large_image;      // Cover art URL
  const char* large_text;       // "From <Album>"
  const char* small_image;      // "play_arrow" / "pause"
  const char* small_text;       // "Playing" / "Paused"
  const char* button1_label;
  const char* button1_url;
  const char* button2_label;
  const char* button2_url;
  int32_t supported_platforms;  // Bitmask (0 = default)
} WispDiscordActivity;

// Heap-allocated payloads (Dart copies fields and calls wisp_discord_free_*).
typedef struct {
  uint64_t id;
  char* username;
  char* display_name;
  char* global_name;
  char* avatar_url;
} WispDiscordUser;

typedef struct {
  int32_t severity;
  char* message;
} WispDiscordLogEvent;

typedef struct {
  int64_t request_id;
  bool success;
  int32_t error_type;
  char* code;
  char* code_verifier;
  char* redirect_uri;
  char* error_msg;
} WispDiscordAuthEvent;

typedef struct {
  int64_t request_id;
  bool success;
  int32_t error_type;
  char* access_token;
  char* refresh_token;
  int32_t token_type;
  int32_t expires_in;
  char* scope;
  char* error_msg;
} WispDiscordTokenEvent;

typedef struct {
  int64_t request_id;
  bool success;
  int32_t error_type;
  char* error_msg;
} WispDiscordResultEvent;

typedef void (*WispDiscordStatusCallback)(
    int32_t status,
    int32_t error,
    int32_t error_detail);
typedef void (*WispDiscordLogCallback)(WispDiscordLogEvent* event);
typedef void (*WispDiscordAuthCallback)(WispDiscordAuthEvent* event);
typedef void (*WispDiscordTokenCallback)(WispDiscordTokenEvent* event);
typedef void (*WispDiscordResultCallback)(WispDiscordResultEvent* event);
typedef void (*WispDiscordTokenExpiredCallback)(void);

// Lifecycle & Callbacks
WISP_EXPORT bool wisp_discord_init(uint64_t client_id);
WISP_EXPORT void wisp_discord_register_callbacks(
    WispDiscordStatusCallback status_cb,
    WispDiscordLogCallback log_cb,
    WispDiscordAuthCallback auth_cb,
    WispDiscordTokenCallback token_cb,
    WispDiscordResultCallback result_cb,
    WispDiscordTokenExpiredCallback token_expired_cb);
WISP_EXPORT void wisp_discord_dispose(void);

// Auth & Connection
WISP_EXPORT void wisp_discord_authorize(
    int64_t request_id,
    const char* scopes_override);
WISP_EXPORT void wisp_discord_abort_authorize(void);
WISP_EXPORT void wisp_discord_get_token(
    int64_t request_id,
    const char* code,
    const char* code_verifier,
    const char* redirect_uri);
WISP_EXPORT void wisp_discord_refresh_token(
    int64_t request_id,
    const char* refresh_token);
WISP_EXPORT void wisp_discord_revoke_token(
    int64_t request_id,
    const char* token);
WISP_EXPORT void wisp_discord_update_token(
    int64_t request_id,
    int32_t token_type,
    const char* access_token);
WISP_EXPORT void wisp_discord_connect(void);
WISP_EXPORT void wisp_discord_disconnect(void);
WISP_EXPORT bool wisp_discord_is_authenticated(void);

// Presence & Profile
WISP_EXPORT void wisp_discord_set_activity(
    int64_t request_id,
    const WispDiscordActivity* activity);
WISP_EXPORT void wisp_discord_clear_activity(void);
WISP_EXPORT WispDiscordUser* wisp_discord_get_current_user(void);

// Memory Cleanup
WISP_EXPORT void wisp_discord_free_log_event(WispDiscordLogEvent* event);
WISP_EXPORT void wisp_discord_free_auth_event(WispDiscordAuthEvent* event);
WISP_EXPORT void wisp_discord_free_token_event(WispDiscordTokenEvent* event);
WISP_EXPORT void wisp_discord_free_result_event(WispDiscordResultEvent* event);
WISP_EXPORT void wisp_discord_free_user(WispDiscordUser* user);

#ifdef __cplusplus
}
#endif

#include "taskbar_toolbar.h"

#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>

#include <algorithm>
#include <cwchar>
#include <string>
#include <variant>

// NOMINMAX is defined in runner/CMakeLists.txt, so Gdiplus headers need min/max
// imported into namespace Gdiplus before inclusion.
namespace Gdiplus {
using std::max;
using std::min;
}  // namespace Gdiplus
#pragma warning(push)
#pragma warning(disable : 4458)
#include <gdiplus.h>
#pragma warning(pop)

namespace {

constexpr char kChannelName[] = "dev.wizeshi.wisp/windows_taskbar";

constexpr UINT kButtonIdLike = 1001;
constexpr UINT kButtonIdPrevious = 1002;
constexpr UINT kButtonIdPlayPause = 1003;
constexpr UINT kButtonIdNext = 1004;

enum IconIndex : int {
  kIconHeartOutline = 0,
  kIconHeartFilled = 1,
  kIconPrevious = 2,
  kIconPlay = 3,
  kIconPause = 4,
  kIconNext = 5,
  kIconCount = 6,
};

constexpr const wchar_t kPersonalizeRegKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize";
constexpr const wchar_t kSystemUsesLightThemeRegValue[] = L"SystemUsesLightTheme";

bool GetBool(const flutter::EncodableMap* map, const char* key,
             bool default_value) {
  if (map == nullptr) {
    return default_value;
  }
  const auto it = map->find(flutter::EncodableValue(key));
  if (it == map->end()) {
    return default_value;
  }
  if (const auto* value = std::get_if<bool>(&it->second)) {
    return *value;
  }
  return default_value;
}

bool QueryIsLightTaskbarTheme() {
  DWORD light_theme = 0;
  DWORD value_size = sizeof(light_theme);
  const LSTATUS status = ::RegGetValueW(
      HKEY_CURRENT_USER, kPersonalizeRegKey, kSystemUsesLightThemeRegValue,
      RRF_RT_REG_DWORD, nullptr, &light_theme, &value_size);
  if (status == ERROR_SUCCESS) {
    return light_theme != 0;
  }
  return false;
}

UINT GetWindowDpi(HWND hwnd) {
  if (hwnd != nullptr) {
    HMONITOR monitor = ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
    if (monitor != nullptr) {
      const UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
      if (dpi != 0) {
        return dpi;
      }
    }
  }
  return 96;
}

int ComputeIconSize(UINT dpi) {
  const int safe_dpi = dpi == 0 ? 96 : static_cast<int>(dpi);
  return std::max(16, ::MulDiv(16, safe_dpi, 96));
}

void BuildHeartPath(Gdiplus::GraphicsPath* path, float scale) {
  auto sx = [scale](float v) { return v * scale; };
  // Right half: top cleft -> right lobe -> bottom tip.
  path->AddBezier(sx(12.0f), sx(6.6f), sx(13.5f), sx(3.8f), sx(17.5f), sx(3.6f),
                  sx(19.6f), sx(5.8f));
  path->AddBezier(sx(19.6f), sx(5.8f), sx(21.8f), sx(8.1f), sx(21.4f),
                  sx(11.7f), sx(18.8f), sx(14.4f));
  path->AddBezier(sx(18.8f), sx(14.4f), sx(16.4f), sx(16.9f), sx(13.6f),
                  sx(19.1f), sx(12.0f), sx(20.2f));
  // Left half: bottom tip -> left lobe -> top cleft.
  path->AddBezier(sx(12.0f), sx(20.2f), sx(10.4f), sx(19.1f), sx(7.6f),
                  sx(16.9f), sx(5.2f), sx(14.4f));
  path->AddBezier(sx(5.2f), sx(14.4f), sx(2.6f), sx(11.7f), sx(2.2f), sx(8.1f),
                  sx(4.4f), sx(5.8f));
  path->AddBezier(sx(4.4f), sx(5.8f), sx(6.5f), sx(3.6f), sx(10.5f), sx(3.8f),
                  sx(12.0f), sx(6.6f));
  path->CloseFigure();
}

HICON RenderVectorIcon(IconIndex icon, int size, bool is_light_theme) {
  Gdiplus::Bitmap bitmap(size, size, PixelFormat32bppARGB);
  Gdiplus::Graphics graphics(&bitmap);
  graphics.Clear(Gdiplus::Color(0, 0, 0, 0));
  graphics.SetSmoothingMode(Gdiplus::SmoothingModeHighQuality);
  graphics.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);

  const float scale = static_cast<float>(size) / 24.0f;
  auto sx = [scale](float v) { return v * scale; };

  const Gdiplus::Color fg = is_light_theme
                                ? Gdiplus::Color(255, 28, 28, 28)
                                : Gdiplus::Color(255, 255, 255, 255);
  Gdiplus::SolidBrush brush(fg);

  switch (icon) {
    case kIconHeartOutline: {
      Gdiplus::GraphicsPath path;
      BuildHeartPath(&path, scale);
      Gdiplus::Pen pen(fg, sx(2.5f));
      pen.SetLineJoin(Gdiplus::LineJoinRound);
      graphics.DrawPath(&pen, &path);
      break;
    }
    case kIconHeartFilled: {
      Gdiplus::GraphicsPath path;
      BuildHeartPath(&path, scale);
      graphics.FillPath(&brush, &path);
      Gdiplus::Pen pen(fg, sx(1.2f));
      pen.SetLineJoin(Gdiplus::LineJoinRound);
      graphics.DrawPath(&pen, &path);
      break;
    }
    case kIconPrevious: {
      graphics.FillRectangle(&brush, sx(4.5f), sx(5.5f), sx(2.5f), sx(13.0f));
      const Gdiplus::PointF tri[3] = {
          {sx(8.0f), sx(12.0f)},
          {sx(19.0f), sx(5.5f)},
          {sx(19.0f), sx(18.5f)},
      };
      graphics.FillPolygon(&brush, tri, 3);
      break;
    }
    case kIconPlay: {
      const Gdiplus::PointF tri[3] = {
          {sx(7.0f), sx(4.8f)},
          {sx(19.5f), sx(12.0f)},
          {sx(7.0f), sx(19.2f)},
      };
      graphics.FillPolygon(&brush, tri, 3);
      break;
    }
    case kIconPause: {
      graphics.FillRectangle(&brush, sx(6.0f), sx(5.0f), sx(4.2f), sx(14.0f));
      graphics.FillRectangle(&brush, sx(13.8f), sx(5.0f), sx(4.2f), sx(14.0f));
      break;
    }
    case kIconNext: {
      const Gdiplus::PointF tri[3] = {
          {sx(5.0f), sx(5.5f)},
          {sx(16.0f), sx(12.0f)},
          {sx(5.0f), sx(18.5f)},
      };
      graphics.FillPolygon(&brush, tri, 3);
      graphics.FillRectangle(&brush, sx(17.0f), sx(5.5f), sx(2.5f), sx(13.0f));
      break;
    }
    case kIconCount:
      break;
  }

  HICON hicon = nullptr;
  if (bitmap.GetHICON(&hicon) != Gdiplus::Ok) {
    return nullptr;
  }
  return hicon;
}

HIMAGELIST CreateIconImageList(int size, bool is_light_theme) {
  HIMAGELIST himl = ::ImageList_Create(size, size, ILC_COLOR32, kIconCount, 0);
  if (himl == nullptr) {
    return nullptr;
  }

  for (int i = 0; i < kIconCount; ++i) {
    HICON hicon =
        RenderVectorIcon(static_cast<IconIndex>(i), size, is_light_theme);
    if (hicon == nullptr) {
      ::ImageList_Destroy(himl);
      return nullptr;
    }
    const int added_index = ::ImageList_AddIcon(himl, hicon);
    ::DestroyIcon(hicon);
    if (added_index < 0) {
      ::ImageList_Destroy(himl);
      return nullptr;
    }
  }
  return himl;
}

void InitButton(THUMBBUTTON* button, UINT id, int bitmap_index,
                const wchar_t* tooltip, bool enabled) {
  *button = THUMBBUTTON{};
  button->dwMask = THB_BITMAP | THB_TOOLTIP | THB_FLAGS;
  button->iId = id;
  button->iBitmap = static_cast<UINT>(bitmap_index);
  ::wcsncpy_s(button->szTip, tooltip, _TRUNCATE);
  button->dwFlags = enabled ? THBF_ENABLED : THBF_DISABLED;
}

}  // namespace

TaskbarToolbar::TaskbarToolbar(HWND hwnd, flutter::BinaryMessenger* messenger)
    : hwnd_(hwnd) {
  Gdiplus::GdiplusStartupInput gdiplus_input;
  Gdiplus::GdiplusStartup(&gdiplus_token_, &gdiplus_input, nullptr);

  taskbar_created_msg_ = ::RegisterWindowMessageW(L"TaskbarButtonCreated");
  if (taskbar_created_msg_ != 0 && hwnd_ != nullptr) {
    ::ChangeWindowMessageFilterEx(hwnd_, taskbar_created_msg_, MSGFLT_ALLOW,
                                  nullptr);
  }

  if (messenger != nullptr) {
    channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger, kChannelName, &flutter::StandardMethodCodec::GetInstance());
    channel_->SetMethodCallHandler([this](const auto& call, auto result) {
      HandleMethodCall(call, std::move(result));
    });
  }
}

TaskbarToolbar::~TaskbarToolbar() {
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
    channel_.reset();
  }
  ReleaseTaskbar();
  if (gdiplus_token_ != 0) {
    Gdiplus::GdiplusShutdown(gdiplus_token_);
    gdiplus_token_ = 0;
  }
}

std::optional<LRESULT> TaskbarToolbar::HandleWindowMessage(
    HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) noexcept {
  if (hwnd != hwnd_) {
    return std::nullopt;
  }

  if (taskbar_created_msg_ != 0 && message == taskbar_created_msg_) {
    InitializeTaskbar();
    return std::nullopt;
  }

  if (message == WM_COMMAND && HIWORD(wparam) == THBN_CLICKED) {
    const UINT button_id = LOWORD(wparam);
    const char* action = nullptr;
    switch (button_id) {
      case kButtonIdLike:
        action = "like";
        break;
      case kButtonIdPrevious:
        action = "previous";
        break;
      case kButtonIdPlayPause:
        action = "playPause";
        break;
      case kButtonIdNext:
        action = "next";
        break;
      default:
        break;
    }
    if (action != nullptr) {
      if (channel_) {
        channel_->InvokeMethod(
            "onButtonClicked",
            std::make_unique<flutter::EncodableValue>(std::string(action)));
      }
      return 0;
    }
    return std::nullopt;
  }

  if (message == WM_DPICHANGED) {
    if (buttons_added_) {
      const UINT new_dpi = HIWORD(wparam);
      const int next_size = ComputeIconSize(new_dpi != 0 ? new_dpi
                                                         : GetWindowDpi(hwnd_));
      if (next_size != icon_size_) {
        RebuildImageList(new_dpi);
        UpdateButtons();
      }
    }
    return std::nullopt;
  }

  if (message == WM_SETTINGCHANGE) {
    if (buttons_added_) {
      const bool light_theme = QueryIsLightTaskbarTheme();
      if (light_theme != is_light_theme_) {
        RebuildImageList(0);
        UpdateButtons();
      }
    }
    return std::nullopt;
  }

  return std::nullopt;
}

void TaskbarToolbar::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (call.method_name() == "updateState") {
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    state_.can_like = GetBool(args, "canLike", false);
    state_.is_liked = GetBool(args, "isLiked", false);
    state_.can_previous = GetBool(args, "canPrevious", false);
    state_.can_play_pause = GetBool(args, "canPlayPause", false);
    state_.is_playing = GetBool(args, "isPlaying", false);
    state_.can_next = GetBool(args, "canNext", false);
    if (buttons_added_) {
      UpdateButtons();
    }
    result->Success();
    return;
  }

  result->NotImplemented();
}

void TaskbarToolbar::InitializeTaskbar() {
  ReleaseTaskbar();

  ITaskbarList3* taskbar = nullptr;
  HRESULT hr = ::CoCreateInstance(CLSID_TaskbarList, nullptr,
                                  CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&taskbar));
  if (FAILED(hr) || taskbar == nullptr) {
    return;
  }

  hr = taskbar->HrInit();
  if (FAILED(hr)) {
    taskbar->Release();
    return;
  }

  taskbar_list_ = taskbar;
  RebuildImageList(0);
  AddButtons();
}

void TaskbarToolbar::RebuildImageList(UINT dpi_override) {
  if (taskbar_list_ == nullptr || gdiplus_token_ == 0) {
    return;
  }

  const UINT dpi = dpi_override != 0 ? dpi_override : GetWindowDpi(hwnd_);
  const int next_size = ComputeIconSize(dpi);
  const bool next_light_theme = QueryIsLightTaskbarTheme();

  HIMAGELIST new_list = CreateIconImageList(next_size, next_light_theme);
  if (new_list == nullptr) {
    return;
  }

  const HRESULT hr = taskbar_list_->ThumbBarSetImageList(hwnd_, new_list);
  if (FAILED(hr)) {
    ::ImageList_Destroy(new_list);
    return;
  }

  if (image_list_ != nullptr) {
    ::ImageList_Destroy(image_list_);
  }
  image_list_ = new_list;
  icon_size_ = next_size;
  is_light_theme_ = next_light_theme;
}

void TaskbarToolbar::AddButtons() {
  if (taskbar_list_ == nullptr || image_list_ == nullptr || buttons_added_) {
    return;
  }

  THUMBBUTTON buttons[4];
  PopulateButtons(buttons);
  const HRESULT hr = taskbar_list_->ThumbBarAddButtons(
      hwnd_, static_cast<UINT>(std::size(buttons)), buttons);
  if (SUCCEEDED(hr)) {
    buttons_added_ = true;
  }
}

void TaskbarToolbar::UpdateButtons() {
  if (taskbar_list_ == nullptr || !buttons_added_) {
    return;
  }

  THUMBBUTTON buttons[4];
  PopulateButtons(buttons);
  taskbar_list_->ThumbBarUpdateButtons(
      hwnd_, static_cast<UINT>(std::size(buttons)), buttons);
}

void TaskbarToolbar::PopulateButtons(THUMBBUTTON (&buttons)[4]) const {
  InitButton(&buttons[0], kButtonIdLike,
             state_.is_liked ? kIconHeartFilled : kIconHeartOutline,
             state_.is_liked ? L"Remove from Likes" : L"Add to Likes",
             state_.can_like);
  InitButton(&buttons[1], kButtonIdPrevious, kIconPrevious, L"Previous",
             state_.can_previous);
  InitButton(&buttons[2], kButtonIdPlayPause,
             state_.is_playing ? kIconPause : kIconPlay,
             state_.is_playing ? L"Pause" : L"Play", state_.can_play_pause);
  InitButton(&buttons[3], kButtonIdNext, kIconNext, L"Next", state_.can_next);
}

void TaskbarToolbar::ReleaseTaskbar() {
  buttons_added_ = false;
  if (taskbar_list_ != nullptr) {
    taskbar_list_->Release();
    taskbar_list_ = nullptr;
  }
  if (image_list_ != nullptr) {
    ::ImageList_Destroy(image_list_);
    image_list_ = nullptr;
  }
  icon_size_ = 0;
}

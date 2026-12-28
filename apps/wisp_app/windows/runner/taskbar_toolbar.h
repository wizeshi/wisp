#ifndef RUNNER_TASKBAR_TOOLBAR_H_
#define RUNNER_TASKBAR_TOOLBAR_H_

#include <windows.h>
#include <commctrl.h>
#include <shobjidl.h>

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>
#include <optional>

// Manages a Win32 taskbar thumbnail toolbar (ITaskbarList3) with monochrome,
// DPI- and theme-aware vector icons for Like, Previous, Play/Pause, and Next.
class TaskbarToolbar {
 public:
  TaskbarToolbar(HWND hwnd, flutter::BinaryMessenger* messenger);
  ~TaskbarToolbar();

  TaskbarToolbar(const TaskbarToolbar&) = delete;
  TaskbarToolbar& operator=(const TaskbarToolbar&) = delete;

  // Handles TaskbarButtonCreated, THBN_CLICKED WM_COMMAND, WM_DPICHANGED, and
  // WM_SETTINGCHANGE messages. Returns std::nullopt when the message should
  // continue propagating to Flutter plugins and Win32Window.
  std::optional<LRESULT> HandleWindowMessage(HWND hwnd, UINT message,
                                             WPARAM wparam,
                                             LPARAM lparam) noexcept;

 private:
  struct ToolbarState {
    bool can_like = false;
    bool is_liked = false;
    bool can_previous = false;
    bool can_play_pause = false;
    bool is_playing = false;
    bool can_next = false;
  };

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void InitializeTaskbar();
  void RebuildImageList(UINT dpi_override);
  void AddButtons();
  void UpdateButtons();
  void PopulateButtons(THUMBBUTTON (&buttons)[4]) const;
  void ReleaseTaskbar();

  HWND hwnd_ = nullptr;
  UINT taskbar_created_msg_ = 0;
  ULONG_PTR gdiplus_token_ = 0;

  ITaskbarList3* taskbar_list_ = nullptr;
  HIMAGELIST image_list_ = nullptr;
  bool buttons_added_ = false;
  bool is_light_theme_ = false;
  int icon_size_ = 0;
  ToolbarState state_{};

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_TASKBAR_TOOLBAR_H_

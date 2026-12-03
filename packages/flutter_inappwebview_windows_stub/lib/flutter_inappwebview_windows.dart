library flutter_inappwebview_windows;

/// No-op Windows plugin registrant stub.
///
/// `newpipeextractor_dart` (Android-only) transitively pulls in
/// `flutter_inappwebview`, whose Windows C++ plugin eagerly creates a WinRT
/// `DispatcherQueueController` on the main UI thread at startup, causing
/// `zikzak_webview_windows` to fail with `unsupported_platform`.
class WindowsInAppWebViewPlatform {
  static void registerWith() {}
}

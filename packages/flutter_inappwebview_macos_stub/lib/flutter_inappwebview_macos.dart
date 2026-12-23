library flutter_inappwebview_macos;

/// No-op macOS plugin registrant stub.
///
/// `newpipeextractor_dart` transitively pulls in `flutter_inappwebview`,
/// whose macOS Swift plugin registers `InAppWebViewFlutterPlugin`, colliding
/// with `zikzak_inappwebview_macos` at compile and runtime.
class MacOSInAppWebViewPlatform {
  static void registerWith() {}
}

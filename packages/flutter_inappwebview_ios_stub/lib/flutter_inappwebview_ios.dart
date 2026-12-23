library flutter_inappwebview_ios;

/// No-op iOS plugin registrant stub.
///
/// `newpipeextractor_dart` transitively pulls in `flutter_inappwebview`,
/// whose iOS Swift plugin registers `InAppWebViewFlutterPlugin`, colliding
/// with `zikzak_inappwebview_ios` at compile and runtime.
class IOSInAppWebViewPlatform {
  static void registerWith() {}
}

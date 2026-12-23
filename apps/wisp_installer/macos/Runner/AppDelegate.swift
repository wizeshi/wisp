import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var lifecycleChannel: FlutterMethodChannel?

  override func applicationDidFinishLaunching(_ notification: Notification) {
    if let window = mainFlutterWindow as? MainFlutterWindow,
       let controller = window.contentViewController as? FlutterViewController {
      lifecycleChannel = FlutterMethodChannel(
        name: "dev.wizeshi.wisp_installer/lifecycle",
        binaryMessenger: controller.engine.binaryMessenger
      )
    }
    super.applicationDidFinishLaunching(notification)
  }

  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard let channel = lifecycleChannel else {
      return .terminateNow
    }
    channel.invokeMethod("shouldTerminate", arguments: nil) { response in
      let allow = (response as? Bool) ?? true
      sender.reply(toApplicationShouldTerminate: allow)
    }
    return .terminateLater
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}

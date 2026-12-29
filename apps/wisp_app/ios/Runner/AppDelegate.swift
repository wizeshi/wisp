import AVKit
import Flutter
import UIKit
import YouTubeKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var hiddenRoutePicker: AVRoutePickerView?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Do NOT touch window?.rootViewController here — with the implicit-engine
    // lifecycle it may not exist yet. Channel setup happens in
    // didInitializeImplicitFlutterEngine below instead.
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()

    let youtubeChannel = FlutterMethodChannel(
      name: "dev.wizeshi.wisp/youtube",
      binaryMessenger: messenger
    )
    youtubeChannel.setMethodCallHandler { [weak self] (call, result) in
      guard let self else { return }

      switch call.method {
      case "getStreamUrlYoutubeKit", "getStreamUrlYoutubeKitIOS":
        guard
          let args = call.arguments as? [String: Any],
          let videoId = args["videoId"] as? String
        else {
          result(FlutterError(
            code: "INVALID_ARGUMENTS",
            message: "Invalid arguments for \(call.method)",
            details: nil
          ))
          return
        }

        Task {
          do {
            let streamDetails = try await self.getStreamDetailsUsingYouTubeKit(videoId: videoId)
            await MainActor.run {
              result(streamDetails)
            }
          } catch {
            await MainActor.run {
              result(FlutterError(
                code: "STREAM_FETCH_FAILED",
                message: error.localizedDescription,
                details: nil
              ))
            }
          }
        }

      case "getYouTubeKitInfo":
        result([
          "available": true,
          "version": "0.4.12+",
          "bundled": true
        ])

      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let systemUiChannel = FlutterMethodChannel(
      name: "dev.wizeshi.wisp/system_ui",
      binaryMessenger: messenger
    )
    systemUiChannel.setMethodCallHandler { [weak self] (call, result) in
      guard let self else { return }

      switch call.method {
      case "showOutputSwitcher":
        let args = call.arguments as? [String: Any]
        let anchorRect: CGRect?
        if let x = args?["x"] as? Double,
           let y = args?["y"] as? Double,
           let width = args?["width"] as? Double,
           let height = args?["height"] as? Double,
           width > 0,
           height > 0 {
          anchorRect = CGRect(x: x, y: y, width: width, height: height)
        } else {
          anchorRect = nil
        }
        DispatchQueue.main.async {
          result(self.presentOutputSwitcher(anchorRect: anchorRect))
        }
      case "excludeFromBackup":
        guard
          let args = call.arguments as? [String: Any],
          let path = args["path"] as? String
        else {
          result(false)
          return
        }
        result(self.excludeFromBackup(path: path))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func presentOutputSwitcher(anchorRect: CGRect?) -> Bool {
    guard let hostView = activeRootView() else {
      return false
    }

    let pickerFrame: CGRect
    if let anchorRect {
      pickerFrame = anchorRect
    } else if UIDevice.current.userInterfaceIdiom == .pad {
      pickerFrame = CGRect(
        x: hostView.bounds.midX - 1,
        y: hostView.bounds.midY - 1,
        width: 2,
        height: 2
      )
    } else {
      pickerFrame = CGRect(x: 0, y: 0, width: 1, height: 1)
    }

    let picker: AVRoutePickerView
    if let existing = hiddenRoutePicker {
      picker = existing
    } else {
      let created = AVRoutePickerView(frame: pickerFrame)
      created.alpha = 0.01
      created.isHidden = false
      hiddenRoutePicker = created
      picker = created
    }
    picker.frame = pickerFrame

    if picker.superview !== hostView {
      picker.removeFromSuperview()
      hostView.addSubview(picker)
    }
    picker.layoutIfNeeded()

    for subview in picker.subviews {
      if let button = subview as? UIButton {
        button.sendActions(for: .touchUpInside)
        return true
      }
    }
    return false
  }

  private func activeRootView() -> UIView? {
    let scenes = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
    let keyWindow = scenes
      .flatMap(\.windows)
      .first(where: \.isKeyWindow)
    return keyWindow?.rootViewController?.view ?? window?.rootViewController?.view
  }

  private func excludeFromBackup(path: String) -> Bool {
    var url = URL(fileURLWithPath: path)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    do {
      try url.setResourceValues(values)
      return true
    } catch {
      return false
    }
  }

  private func getStreamDetailsUsingYouTubeKit(videoId: String) async throws -> [String: Any] {
    let video = YouTube(videoID: videoId, methods: [.local, .remote])

    // iOS uses media_kit / libmpv, which decodes both Opus/WebM and AAC/M4A natively.
    guard
      let audioStream = try await video.streams
        .filterAudioOnly()
        .highestAudioBitrateStream()
    else {
      throw NSError(
        domain: "dev.wizeshi.wisp.youtube",
        code: -1,
        userInfo: [NSLocalizedDescriptionKey: "No audio-only stream available for \(videoId)"]
      )
    }

    return [
      "url": audioStream.url.absoluteString,
      "format": audioStream.fileExtension.rawValue,
      "bitrate": audioStream.bitrate ?? 160000
    ]
  }
}

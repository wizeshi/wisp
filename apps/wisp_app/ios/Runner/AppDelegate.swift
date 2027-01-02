import AVFoundation
import AVKit
import Flutter
import MediaPlayer
import UIKit
import YouTubeKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var hiddenRoutePicker: AVRoutePickerView?
  private var remoteVolumeInterceptor: RemoteVolumeButtonInterceptor?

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
      case "assertPlaybackAudioSession":
        result(self.assertPlaybackAudioSession())
      case "getAudioSessionDebugInfo":
        result(self.getAudioSessionDebugInfo())
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let remoteVolumeChannel = FlutterMethodChannel(
      name: "dev.wizeshi.wisp/remote_volume",
      binaryMessenger: messenger
    )
    let interceptor = RemoteVolumeButtonInterceptor(channel: remoteVolumeChannel) { [weak self] in
      self?.activeRootView()
    }
    self.remoteVolumeInterceptor = interceptor
    remoteVolumeChannel.setMethodCallHandler { (call, result) in
      switch call.method {
      case "enable":
        DispatchQueue.main.async {
          result(interceptor.enable())
        }
      case "disable":
        DispatchQueue.main.async {
          interceptor.disable()
          result(true)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func assertPlaybackAudioSession() -> Bool {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(
        .playback,
        mode: .default,
        policy: .longFormAudio,
        options: []
      )
      try session.setActive(true)
      DispatchQueue.main.async {
        UIApplication.shared.beginReceivingRemoteControlEvents()
      }
      return true
    } catch {
      NSLog("[Wisp/AudioSession] assertPlaybackAudioSession failed: \(error)")
      return false
    }
  }

  private func getAudioSessionDebugInfo() -> [String: Any] {
    let session = AVAudioSession.sharedInstance()
    let optionsRaw = session.categoryOptions.rawValue
    var optionNames: [String] = []
    if session.categoryOptions.contains(.mixWithOthers) {
      optionNames.append("mixWithOthers")
    }
    if session.categoryOptions.contains(.duckOthers) {
      optionNames.append("duckOthers")
    }
    if session.categoryOptions.contains(.allowBluetooth) {
      optionNames.append("allowBluetooth")
    }
    if session.categoryOptions.contains(.allowBluetoothA2DP) {
      optionNames.append("allowBluetoothA2DP")
    }
    if session.categoryOptions.contains(.allowAirPlay) {
      optionNames.append("allowAirPlay")
    }
    if session.categoryOptions.contains(.defaultToSpeaker) {
      optionNames.append("defaultToSpeaker")
    }

    let nowPlayingKeys = MPNowPlayingInfoCenter.default().nowPlayingInfo?.keys.map { $0 }.sorted() ?? []
    let cc = MPRemoteCommandCenter.shared()
    let remoteCommandEnabled: [String: Bool] = [
      "togglePlayPause": cc.togglePlayPauseCommand.isEnabled,
      "play": cc.playCommand.isEnabled,
      "pause": cc.pauseCommand.isEnabled,
      "nextTrack": cc.nextTrackCommand.isEnabled,
      "previousTrack": cc.previousTrackCommand.isEnabled,
    ]

    return [
      "category": session.category.rawValue,
      "mode": session.mode.rawValue,
      "categoryOptionsRaw": optionsRaw,
      "categoryOptions": optionNames,
      "routeSharingPolicy": session.routeSharingPolicy.rawValue,
      "otherAudioPlaying": session.isOtherAudioPlaying,
      "nowPlayingInfoKeys": nowPlayingKeys,
      "remoteCommandEnabled": remoteCommandEnabled,
    ]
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

/// Intercepts foreground hardware volume button presses on iOS when Wisp is
/// controlling a remote Handoff target. Uses an off-screen `MPVolumeView` to
/// suppress the local system volume HUD and KVO on `AVAudioSession.outputVolume`
/// while keeping the local slider centered at 0.5 so Up/Down presses always
/// emit a delta without hitting 0.0 / 1.0 bounds.
private final class RemoteVolumeButtonInterceptor {
  private let channel: FlutterMethodChannel
  private let rootViewProvider: () -> UIView?
  private let baselineVolume: Float = 0.5

  private var volumeView: MPVolumeView?
  private var volumeSlider: UISlider?
  private var volumeObservation: NSKeyValueObservation?
  private var savedLocalVolume: Float?
  private var isEnabled = false
  private var isSuppressingCallback = false

  init(channel: FlutterMethodChannel, rootViewProvider: @escaping () -> UIView?) {
    self.channel = channel
    self.rootViewProvider = rootViewProvider
  }

  func enable() -> Bool {
    guard !isEnabled else { return true }
    guard let hostView = rootViewProvider() else { return false }

    let session = AVAudioSession.sharedInstance()
    savedLocalVolume = session.outputVolume

    let view = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
    view.alpha = 0.01
    view.isUserInteractionEnabled = false
    view.showsRouteButton = false
    hostView.addSubview(view)
    view.layoutIfNeeded()
    volumeView = view
    volumeSlider = view.subviews.compactMap { $0 as? UISlider }.first

    isEnabled = true
    setSliderProgrammatically(baselineVolume)

    volumeObservation = session.observe(\.outputVolume, options: [.new]) { [weak self] _, change in
      guard let self, self.isEnabled, !self.isSuppressingCallback else { return }
      guard let newVolume = change.newValue else { return }
      let delta = newVolume - self.baselineVolume
      if abs(delta) < 0.005 { return }
      DispatchQueue.main.async {
        guard self.isEnabled else { return }
        self.channel.invokeMethod("onHardwareVolumeDelta", arguments: ["delta": Double(delta)])
        self.setSliderProgrammatically(self.baselineVolume)
      }
    }
    return true
  }

  func disable() {
    guard isEnabled else { return }
    isEnabled = false
    volumeObservation?.invalidate()
    volumeObservation = nil

    if let saved = savedLocalVolume {
      setSliderProgrammatically(saved)
      savedLocalVolume = nil
    }
    volumeSlider = nil
    volumeView?.removeFromSuperview()
    volumeView = nil
  }

  private func setSliderProgrammatically(_ value: Float) {
    guard let slider = volumeSlider else { return }
    isSuppressingCallback = true
    slider.value = value
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
      self?.isSuppressingCallback = false
    }
  }
}

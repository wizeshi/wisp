import AVFoundation
import Flutter
import UIKit

public class WispAudioOutputInfoPlugin: NSObject, FlutterPlugin {
  private static let methodChannelName = "dev.wizeshi.wisp_audio_output_info"
  private static let outputDevicesChannelName = "dev.wizeshi.wisp_audio_output_info/outputDevices"
  private static let activeOutputDeviceChannelName = "dev.wizeshi.wisp_audio_output_info/activeOutputDevice"

  private var methodChannel: FlutterMethodChannel?
  private var outputDevicesChannel: FlutterEventChannel?
  private var activeOutputDeviceChannel: FlutterEventChannel?
  private var outputDevicesHandler: OutputDevicesStreamHandler?
  private var activeOutputDeviceHandler: ActiveOutputDeviceStreamHandler?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = WispAudioOutputInfoPlugin()

    let methodChannel = FlutterMethodChannel(
      name: methodChannelName,
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(instance, channel: methodChannel)
    instance.methodChannel = methodChannel

    let outputDevicesChannel = FlutterEventChannel(
      name: outputDevicesChannelName,
      binaryMessenger: registrar.messenger()
    )
    let outputDevicesHandler = OutputDevicesStreamHandler()
    outputDevicesChannel.setStreamHandler(outputDevicesHandler)
    instance.outputDevicesChannel = outputDevicesChannel
    instance.outputDevicesHandler = outputDevicesHandler

    let activeOutputDeviceChannel = FlutterEventChannel(
      name: activeOutputDeviceChannelName,
      binaryMessenger: registrar.messenger()
    )
    let activeOutputDeviceHandler = ActiveOutputDeviceStreamHandler()
    activeOutputDeviceChannel.setStreamHandler(activeOutputDeviceHandler)
    instance.activeOutputDeviceChannel = activeOutputDeviceChannel
    instance.activeOutputDeviceHandler = activeOutputDeviceHandler
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getCurrentOutput":
      result(AVAudioSessionRouteReader.currentOutputMap())
    case "getOutputDevices":
      result(AVAudioSessionRouteReader.outputDevicesList())
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

private final class OutputDevicesStreamHandler: NSObject, FlutterStreamHandler {
  private var eventSink: FlutterEventSink?
  private var routeObserver: NSObjectProtocol?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    emit()
    routeObserver = NotificationCenter.default.addObserver(
      forName: AVAudioSession.routeChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.emit()
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    if let observer = routeObserver {
      NotificationCenter.default.removeObserver(observer)
      routeObserver = nil
    }
    eventSink = nil
    return nil
  }

  private func emit() {
    guard let eventSink else { return }
    let devices = AVAudioSessionRouteReader.outputDevicesList()
    DispatchQueue.main.async {
      eventSink(devices)
    }
  }

  deinit {
    if let observer = routeObserver {
      NotificationCenter.default.removeObserver(observer)
    }
  }
}

private final class ActiveOutputDeviceStreamHandler: NSObject, FlutterStreamHandler {
  private var eventSink: FlutterEventSink?
  private var routeObserver: NSObjectProtocol?
  private var hasEmitted = false
  private var lastSignature: String?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    hasEmitted = false
    lastSignature = nil
    emit(force: true)
    routeObserver = NotificationCenter.default.addObserver(
      forName: AVAudioSession.routeChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      self?.emit(force: false)
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    if let observer = routeObserver {
      NotificationCenter.default.removeObserver(observer)
      routeObserver = nil
    }
    eventSink = nil
    hasEmitted = false
    lastSignature = nil
    return nil
  }

  private func emit(force: Bool) {
    guard let eventSink else { return }
    let current = AVAudioSessionRouteReader.currentOutputMap()
    let signature: String? = current.map { map in
      let id = (map["id"] as? String) ?? ""
      let name = (map["name"] as? String) ?? ""
      let kind = (map["kind"] as? String) ?? ""
      return "\(id)|\(name)|\(kind)"
    }
    if !force && hasEmitted && signature == lastSignature {
      return
    }
    hasEmitted = true
    lastSignature = signature
    DispatchQueue.main.async {
      eventSink(current)
    }
  }

  deinit {
    if let observer = routeObserver {
      NotificationCenter.default.removeObserver(observer)
    }
  }
}

private enum AVAudioSessionRouteReader {
  static func outputDevicesList() -> [[String: Any?]] {
    let session = AVAudioSession.sharedInstance()
    let route = session.currentRoute
    let inputUIDs = Set(route.inputs.map(\.uid))
    let inputPortTypes = Set(route.inputs.map(\.portType))
    let sampleRate = session.sampleRate > 0 ? Int(session.sampleRate.rounded()) : nil

    return route.outputs.enumerated().map { index, port in
      let hasInput = inputUIDs.contains(port.uid) || inputPortTypes.contains(port.portType)
      return mapPort(
        port,
        hasInput: hasInput,
        isCurrent: index == 0,
        sampleRate: sampleRate,
        fallbackChannels: session.outputNumberOfChannels
      )
    }
  }

  static func currentOutputMap() -> [String: Any?]? {
    let session = AVAudioSession.sharedInstance()
    let route = session.currentRoute
    guard let port = route.outputs.first else {
      return nil
    }
    let inputUIDs = Set(route.inputs.map(\.uid))
    let inputPortTypes = Set(route.inputs.map(\.portType))
    let hasInput = inputUIDs.contains(port.uid) || inputPortTypes.contains(port.portType)
    let sampleRate = session.sampleRate > 0 ? Int(session.sampleRate.rounded()) : nil

    return mapPort(
      port,
      hasInput: hasInput,
      isCurrent: true,
      sampleRate: sampleRate,
      fallbackChannels: session.outputNumberOfChannels
    )
  }

  private static func mapPort(
    _ port: AVAudioSessionPortDescription,
    hasInput: Bool,
    isCurrent: Bool,
    sampleRate: Int?,
    fallbackChannels: Int
  ) -> [String: Any?] {
    let (kind, connectionType) = classify(portType: port.portType, name: port.portName)
    let channels = port.channels?.count ?? fallbackChannels

    return [
      "id": port.uid,
      "platformId": port.uid,
      "name": port.portName,
      "fullName": port.portName,
      "kind": kind,
      "connectionType": connectionType,
      "hasInput": hasInput,
      "hasOutput": true,
      "isCurrent": isCurrent,
      "manufacturer": nil,
      "model": nil,
      "description": port.portName,
      "sampleRate": sampleRate,
      "channelCount": channels > 0 ? channels : nil,
      "platformTransport": port.portType.rawValue,
    ]
  }

  private static func classify(portType: AVAudioSession.Port, name: String) -> (String, String) {
    let lower = name.lowercased()
    switch portType {
    case .builtInSpeaker:
      return ("speakers", "integrated")
    case .builtInReceiver:
      return ("receiver", "integrated")
    case .headphones:
      return ("headphones", "analog")
    case .bluetoothA2DP:
      if lower.contains("airpods") || lower.contains("earbud") || lower.contains("buds") {
        return ("earbuds", "bluetooth")
      }
      return ("headphones", "bluetooth")
    case .bluetoothHFP:
      return ("headset", "bluetooth")
    case .bluetoothLE:
      if lower.contains("airpods") || lower.contains("earbud") || lower.contains("buds") {
        return ("earbuds", "bluetoothLe")
      }
      return ("headphones", "bluetoothLe")
    case .airPlay:
      return ("remote", "network")
    case .HDMI:
      return ("hdmi", "hdmi")
    case .usbAudio:
      return ("speakers", "usb")
    case .lineOut:
      return ("lineOut", "analog")
    case .carAudio:
      return ("speakers", "unknown")
    default:
      return ("unknown", "unknown")
    }
  }
}

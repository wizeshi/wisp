import AudioToolbox
import Cocoa
import CoreAudio
import FlutterMacOS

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
      binaryMessenger: registrar.messenger
    )
    registrar.addMethodCallDelegate(instance, channel: methodChannel)
    instance.methodChannel = methodChannel

    let outputDevicesChannel = FlutterEventChannel(
      name: outputDevicesChannelName,
      binaryMessenger: registrar.messenger
    )
    let outputDevicesHandler = OutputDevicesStreamHandler()
    outputDevicesChannel.setStreamHandler(outputDevicesHandler)
    instance.outputDevicesChannel = outputDevicesChannel
    instance.outputDevicesHandler = outputDevicesHandler

    let activeOutputDeviceChannel = FlutterEventChannel(
      name: activeOutputDeviceChannelName,
      binaryMessenger: registrar.messenger
    )
    let activeOutputDeviceHandler = ActiveOutputDeviceStreamHandler()
    activeOutputDeviceChannel.setStreamHandler(activeOutputDeviceHandler)
    instance.activeOutputDeviceChannel = activeOutputDeviceChannel
    instance.activeOutputDeviceHandler = activeOutputDeviceHandler
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getCurrentOutput":
      result(CoreAudioDeviceReader.currentOutputMap())
    case "getOutputDevices":
      result(CoreAudioDeviceReader.outputDevicesList())
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

private final class CoreAudioChangeObserver {
  private let queue = DispatchQueue(label: "dev.wizeshi.wisp_audio_output_info.coreaudio")
  private var devicesListenerBlock: AudioObjectPropertyListenerBlock?
  private var defaultOutputListenerBlock: AudioObjectPropertyListenerBlock?
  private var pendingWorkItem: DispatchWorkItem?
  private var onChange: (() -> Void)?
  private var isObserving = false

  private var devicesAddress = AudioObjectPropertyAddress(
    mSelector: kAudioHardwarePropertyDevices,
    mScope: kAudioObjectPropertyScopeGlobal,
    mElement: kAudioObjectPropertyElementMain
  )

  private var defaultOutputAddress = AudioObjectPropertyAddress(
    mSelector: kAudioHardwarePropertyDefaultOutputDevice,
    mScope: kAudioObjectPropertyScopeGlobal,
    mElement: kAudioObjectPropertyElementMain
  )

  func start(onChange: @escaping () -> Void) {
    stop()
    self.onChange = onChange

    let systemObject = AudioObjectID(kAudioObjectSystemObject)
    let devicesBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
      self?.scheduleEmit()
    }
    let defaultBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
      self?.scheduleEmit()
    }

    devicesListenerBlock = devicesBlock
    defaultOutputListenerBlock = defaultBlock

    AudioObjectAddPropertyListenerBlock(systemObject, &devicesAddress, queue, devicesBlock)
    AudioObjectAddPropertyListenerBlock(systemObject, &defaultOutputAddress, queue, defaultBlock)
    isObserving = true
  }

  func stop() {
    pendingWorkItem?.cancel()
    pendingWorkItem = nil

    if isObserving {
      let systemObject = AudioObjectID(kAudioObjectSystemObject)
      if let block = devicesListenerBlock {
        AudioObjectRemovePropertyListenerBlock(systemObject, &devicesAddress, queue, block)
      }
      if let block = defaultOutputListenerBlock {
        AudioObjectRemovePropertyListenerBlock(systemObject, &defaultOutputAddress, queue, block)
      }
      isObserving = false
    }

    devicesListenerBlock = nil
    defaultOutputListenerBlock = nil
    onChange = nil
  }

  private func scheduleEmit() {
    pendingWorkItem?.cancel()
    let workItem = DispatchWorkItem { [weak self] in
      guard let callback = self?.onChange else { return }
      DispatchQueue.main.async {
        callback()
      }
    }
    pendingWorkItem = workItem
    queue.asyncAfter(deadline: .now() + .milliseconds(100), execute: workItem)
  }

  deinit {
    stop()
  }
}

private final class OutputDevicesStreamHandler: NSObject, FlutterStreamHandler {
  private var eventSink: FlutterEventSink?
  private let observer = CoreAudioChangeObserver()

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    emit()
    observer.start { [weak self] in
      self?.emit()
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    observer.stop()
    eventSink = nil
    return nil
  }

  private func emit() {
    guard let eventSink else { return }
    let devices = CoreAudioDeviceReader.outputDevicesList()
    DispatchQueue.main.async {
      eventSink(devices)
    }
  }
}

private final class ActiveOutputDeviceStreamHandler: NSObject, FlutterStreamHandler {
  private var eventSink: FlutterEventSink?
  private let observer = CoreAudioChangeObserver()
  private var hasEmitted = false
  private var lastSignature: String?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    hasEmitted = false
    lastSignature = nil
    emit(force: true)
    observer.start { [weak self] in
      self?.emit(force: false)
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    observer.stop()
    eventSink = nil
    hasEmitted = false
    lastSignature = nil
    return nil
  }

  private func emit(force: Bool) {
    guard let eventSink else { return }
    let current = CoreAudioDeviceReader.currentOutputMap()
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
}

private enum CoreAudioDeviceReader {
  static func outputDevicesList() -> [[String: Any?]] {
    let defaultOutputID = getDefaultOutputDeviceID()
    let deviceIDs = getAllDeviceIDs()

    var results: [[String: Any?]] = []
    results.reserveCapacity(deviceIDs.count)

    for deviceID in deviceIDs {
      let outputChannels = channelCount(for: deviceID, scope: kAudioObjectPropertyScopeOutput)
      if outputChannels <= 0 { continue }
      let inputChannels = channelCount(for: deviceID, scope: kAudioObjectPropertyScopeInput)
      let isCurrent = (defaultOutputID != kAudioObjectUnknown && deviceID == defaultOutputID)
      results.append(
        deviceInfoMap(
          deviceID: deviceID,
          outputChannels: outputChannels,
          hasInput: inputChannels > 0,
          isCurrent: isCurrent
        )
      )
    }

    return results
  }

  static func currentOutputMap() -> [String: Any?]? {
    let defaultOutputID = getDefaultOutputDeviceID()
    if defaultOutputID == kAudioObjectUnknown {
      return nil
    }
    let outputChannels = channelCount(for: defaultOutputID, scope: kAudioObjectPropertyScopeOutput)
    if outputChannels <= 0 {
      return nil
    }
    let inputChannels = channelCount(for: defaultOutputID, scope: kAudioObjectPropertyScopeInput)
    return deviceInfoMap(
      deviceID: defaultOutputID,
      outputChannels: outputChannels,
      hasInput: inputChannels > 0,
      isCurrent: true
    )
  }

  private static func deviceInfoMap(
    deviceID: AudioDeviceID,
    outputChannels: Int,
    hasInput: Bool,
    isCurrent: Bool
  ) -> [String: Any?] {
    let uid = getStringProperty(deviceID, selector: kAudioDevicePropertyDeviceUID) ?? String(deviceID)
    let name = getStringProperty(deviceID, selector: kAudioObjectPropertyName)
    let manufacturer = getStringProperty(deviceID, selector: kAudioObjectPropertyManufacturer)
    let model = getStringProperty(deviceID, selector: kAudioDevicePropertyModelUID)
    let sampleRate = getNominalSampleRate(deviceID)
    let transportType = getUInt32Property(deviceID, selector: kAudioDevicePropertyTransportType) ?? 0
    let dataSource = getUInt32Property(
      deviceID,
      selector: kAudioDevicePropertyDataSource,
      scope: kAudioObjectPropertyScopeOutput
    )

    let connectionType = mapConnectionType(transportType)
    let kind = mapOutputKind(
      transportType: transportType,
      dataSource: dataSource,
      name: name
    )
    let transportString = transportType == 0 ? nil : fourCCString(transportType)

    return [
      "id": uid,
      "platformId": uid,
      "name": name,
      "fullName": name,
      "kind": kind,
      "connectionType": connectionType,
      "hasInput": hasInput,
      "hasOutput": true,
      "isCurrent": isCurrent,
      "manufacturer": manufacturer,
      "model": model,
      "description": name,
      "sampleRate": sampleRate,
      "channelCount": outputChannels,
      "platformTransport": transportString,
    ]
  }

  private static func getDefaultOutputDeviceID() -> AudioDeviceID {
    var deviceID = AudioDeviceID(kAudioObjectUnknown)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    let status = AudioObjectGetPropertyData(
      AudioObjectID(kAudioObjectSystemObject),
      &address,
      0,
      nil,
      &size,
      &deviceID
    )
    return status == noErr ? deviceID : AudioDeviceID(kAudioObjectUnknown)
  }

  private static func getAllDeviceIDs() -> [AudioDeviceID] {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDevices,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    var dataSize: UInt32 = 0
    let systemObject = AudioObjectID(kAudioObjectSystemObject)
    guard AudioObjectGetPropertyDataSize(systemObject, &address, 0, nil, &dataSize) == noErr,
          dataSize > 0
    else {
      return []
    }

    let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
    var deviceIDs = [AudioDeviceID](repeating: kAudioObjectUnknown, count: count)
    guard AudioObjectGetPropertyData(systemObject, &address, 0, nil, &dataSize, &deviceIDs) == noErr else {
      return []
    }
    return deviceIDs
  }

  private static func channelCount(for deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyStreamConfiguration,
      mScope: scope,
      mElement: kAudioObjectPropertyElementMain
    )
    var dataSize: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &dataSize) == noErr,
          dataSize >= MemoryLayout<AudioBufferList>.size
    else {
      return 0
    }

    let rawPointer = UnsafeMutableRawPointer.allocate(
      byteCount: Int(dataSize),
      alignment: MemoryLayout<AudioBufferList>.alignment
    )
    defer { rawPointer.deallocate() }

    guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, rawPointer) == noErr else {
      return 0
    }

    let bufferList = UnsafeMutableAudioBufferListPointer(
      rawPointer.assumingMemoryBound(to: AudioBufferList.self)
    )
    var channels = 0
    for buffer in bufferList {
      channels += Int(buffer.mNumberChannels)
    }
    return channels
  }

  private static func getStringProperty(
    _ deviceID: AudioDeviceID,
    selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
  ) -> String? {
    var address = AudioObjectPropertyAddress(
      mSelector: selector,
      mScope: scope,
      mElement: kAudioObjectPropertyElementMain
    )
    guard AudioObjectHasProperty(deviceID, &address) else { return nil }

    var unmanagedString: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    let status = withUnsafeMutablePointer(to: &unmanagedString) { ptr in
      AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, ptr)
    }
    guard status == noErr, let cfString = unmanagedString?.takeRetainedValue() else {
      return nil
    }
    let result = (cfString as String).trimmingCharacters(in: .whitespacesAndNewlines)
    return result.isEmpty ? nil : result
  }

  private static func getUInt32Property(
    _ deviceID: AudioDeviceID,
    selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
  ) -> UInt32? {
    var address = AudioObjectPropertyAddress(
      mSelector: selector,
      mScope: scope,
      mElement: kAudioObjectPropertyElementMain
    )
    guard AudioObjectHasProperty(deviceID, &address) else { return nil }

    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value) == noErr else {
      return nil
    }
    return value
  }

  private static func getNominalSampleRate(_ deviceID: AudioDeviceID) -> Int? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyNominalSampleRate,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    guard AudioObjectHasProperty(deviceID, &address) else { return nil }

    var sampleRate: Float64 = 0
    var size = UInt32(MemoryLayout<Float64>.size)
    guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &sampleRate) == noErr,
          sampleRate > 0
    else {
      return nil
    }
    return Int(sampleRate.rounded())
  }

  private static func mapConnectionType(_ transportType: UInt32) -> String {
    switch transportType {
    case kAudioDeviceTransportTypeBuiltIn:
      return "integrated"
    case kAudioDeviceTransportTypeUSB:
      return "usb"
    case kAudioDeviceTransportTypeBluetooth:
      return "bluetooth"
    case kAudioDeviceTransportTypeBluetoothLE:
      return "bluetoothLe"
    case kAudioDeviceTransportTypeHDMI:
      return "hdmi"
    case kAudioDeviceTransportTypeDisplayPort:
      return "displayPort"
    case kAudioDeviceTransportTypePCI, kAudioDeviceTransportTypeThunderbolt:
      return "pci"
    case kAudioDeviceTransportTypeAirPlay, kAudioDeviceTransportTypeAVB:
      return "network"
    case kAudioDeviceTransportTypeVirtual,
      kAudioDeviceTransportTypeAggregate,
      kAudioDeviceTransportTypeAutoAggregate:
      return "virtual"
    default:
      return "unknown"
    }
  }

  private static func mapOutputKind(
    transportType: UInt32,
    dataSource: UInt32?,
    name: String?
  ) -> String {
    if let dataSource {
      switch fourCCString(dataSource) {
      case "ispk":
        return "speakers"
      case "hdpn":
        return "headphones"
      case "line":
        return "lineOut"
      case "spdf":
        return "digitalOut"
      default:
        break
      }
    }

    switch transportType {
    case kAudioDeviceTransportTypeHDMI:
      return "hdmi"
    case kAudioDeviceTransportTypeDisplayPort:
      return "displayPort"
    case kAudioDeviceTransportTypeAirPlay:
      return "remote"
    case kAudioDeviceTransportTypeVirtual,
      kAudioDeviceTransportTypeAggregate,
      kAudioDeviceTransportTypeAutoAggregate:
      return "virtual"
    default:
      break
    }

    if let lower = name?.lowercased() {
      if lower.contains("airpods") || lower.contains("earbud") || lower.contains("buds") {
        return "earbuds"
      }
      if lower.contains("headset") {
        return "headset"
      }
      if lower.contains("headphone") || lower.contains("beats") || lower.contains("wh-") || lower.contains("wf-") {
        return "headphones"
      }
      if lower.contains("soundbar") {
        return "soundbar"
      }
      if lower.contains("tv") || lower.contains("television") {
        return "television"
      }
      if lower.contains("speaker") {
        return "speakers"
      }
    }

    if transportType == kAudioDeviceTransportTypeBuiltIn {
      return "speakers"
    }
    return "unknown"
  }

  private static func fourCCString(_ value: UInt32) -> String {
    let bytes: [UInt8] = [
      UInt8((value >> 24) & 0xFF),
      UInt8((value >> 16) & 0xFF),
      UInt8((value >> 8) & 0xFF),
      UInt8(value & 0xFF),
    ]
    let chars = bytes.map { byte -> Character in
      if byte >= 0x20 && byte <= 0x7E {
        return Character(UnicodeScalar(byte))
      }
      return "?"
    }
    return String(chars)
  }
}

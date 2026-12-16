import AudioToolbox
import CoreAudio
import Foundation

struct Microphone: Equatable {
  let id: AudioDeviceID
  let uid: String
  let name: String

  // Device IDs can change on reconnect. Only persist the hardware UID.
  static func resolve(uid: String?, system: AudioDeviceID, devices: [Microphone]) -> AudioDeviceID {
    guard let uid else { return system }
    return devices.first { $0.uid == uid }?.id ?? 0
  }

  static func available() -> [Microphone] {
    var property = address(kAudioHardwarePropertyDevices)
    let system = AudioObjectID(kAudioObjectSystemObject)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(system, &property, 0, nil, &size) == noErr, size > 0 else {
      return []
    }
    var devices = [AudioDeviceID](
      repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.stride)
    guard AudioObjectGetPropertyData(system, &property, 0, nil, &size, &devices) == noErr else {
      return []
    }
    return devices.compactMap { id -> Microphone? in
      var streams = address(kAudioDevicePropertyStreams)
      streams.mScope = kAudioDevicePropertyScopeInput
      var bytes: UInt32 = 0
      guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &bytes) == noErr, bytes > 0,
        flag(id, kAudioDevicePropertyDeviceIsAlive) != false,
        flag(id, kAudioDevicePropertyIsHidden) != true,
        let uid = string(id, kAudioDevicePropertyDeviceUID),
        let name = string(id, kAudioObjectPropertyName)
      else { return nil }
      return Microphone(id: id, uid: uid, name: name)
    }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress
  {
    AudioObjectPropertyAddress(
      mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
  }
  private static func flag(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> Bool? {
    var property = address(selector)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout.size(ofValue: value))
    guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr else {
      return nil
    }
    return value != 0
  }
  private static func string(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector)
    -> String?
  {
    var property = address(selector)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout.size(ofValue: value))
    guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr else {
      return nil
    }
    return value?.takeRetainedValue() as String?
  }

  static func select(_ id: AudioDeviceID, on unit: AudioUnit) throws {
    var device = id
    var bytes = UInt32(MemoryLayout.size(ofValue: device))
    let status = AudioUnitSetProperty(
      unit, kAudioOutputUnitProperty_CurrentDevice,
      kAudioUnitScope_Global, 0, &device, bytes)
    guard status == noErr else {
      throw Problem(
        "Couldn’t select this microphone (\(status)). Choose another in Microphone input.")
    }
    device = 0
    guard
      AudioUnitGetProperty(
        unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
        &device, &bytes) == noErr, device == id
    else { throw Problem("The selected microphone isn’t available.") }
  }
}

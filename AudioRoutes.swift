import CoreAudio
import Foundation

struct AudioRoute: Equatable {
  var input: AudioDeviceID?
  var output: AudioDeviceID?
  var outputRate: Double = 0
  var outputChannels: UInt32 = 0

  mutating func readOutputFormat() {
    guard let output, output != 0 else { return }
    var format = AudioStreamBasicDescription()
    var bytes = UInt32(MemoryLayout.size(ofValue: format))
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyStreamFormat,
      mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    if AudioObjectGetPropertyData(output, &address, 0, nil, &bytes, &format) == noErr {
      outputRate = format.mSampleRate
      outputChannels = format.mChannelsPerFrame
    }
  }

  var ready: Bool { input != 0 && output != 0 }

  static func current(mode: Int, microphoneUID: String? = nil) -> Self {
    func device(_ selector: AudioObjectPropertySelector) -> AudioDeviceID {
      var address = AudioObjectPropertyAddress(
        mSelector: selector,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
      var id: AudioDeviceID = 0
      var bytes = UInt32(MemoryLayout.size(ofValue: id))
      let status = AudioObjectGetPropertyData(
        AudioObjectID(kAudioObjectSystemObject),
        &address, 0, nil, &bytes, &id)
      return status == noErr ? id : 0
    }
    var route = Self(
      input: mode == 0
        ? nil
        : Microphone.resolve(
          uid: microphoneUID,
          system: device(kAudioHardwarePropertyDefaultInputDevice),
          devices: microphoneUID == nil ? [] : Microphone.available()),
      output: mode == 1 ? nil : device(kAudioHardwarePropertyDefaultOutputDevice))
    route.readOutputFormat()
    return route
  }
}

@MainActor final class RouteMonitor {
  private let system = AudioObjectID(kAudioObjectSystemObject)
  private var listeners:
    [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
  private var pending: Task<Void, Never>?
  private var generation = 0
  private var last: AudioRoute?
  private var onChange: (@MainActor (AudioRoute) -> Void)?

  func changed(_ route: AudioRoute) {
    guard route != last else { return }
    last = route
    onChange?(route)
  }

  func watch(
    mode: Int, microphoneUID: String? = nil, change: @escaping @MainActor (AudioRoute) -> Void
  ) {
    cancel()
    let token = generation
    last = AudioRoute.current(mode: mode, microphoneUID: microphoneUID)
    onChange = change
    let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
      Task { @MainActor in
        guard let self, self.generation == token else { return }
        self.settle { [weak self] in
          self?.changed(.current(mode: mode, microphoneUID: microphoneUID))
        }
      }
    }
    for selector in [
      kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDefaultOutputDevice,
      kAudioHardwarePropertyDevices,
    ] {
      var address = AudioObjectPropertyAddress(
        mSelector: selector,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
      if AudioObjectAddPropertyListenerBlock(system, &address, .main, listener) == noErr {
        listeners.append((system, address, listener))
      }
    }
    if let output = last?.output, output != 0 {
      for (selector, scope) in [
        (kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal),
        (kAudioDevicePropertyStreamConfiguration, kAudioObjectPropertyScopeOutput),
      ] {
        var address = AudioObjectPropertyAddress(
          mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        if AudioObjectAddPropertyListenerBlock(output, &address, .main, listener) == noErr {
          listeners.append((output, address, listener))
        }
      }
    }
  }

  // Bluetooth devices can announce several routing changes during a single switch.
  func settle(_ action: @escaping @MainActor () -> Void) {
    pending?.cancel()
    pending = Task {
      do { try await Task.sleep(for: .milliseconds(420)) } catch { return }
      action()
    }
  }

  func cancel() {
    generation += 1
    pending?.cancel()
    pending = nil
    last = nil
    onChange = nil
    for (object, var address, listener) in listeners {
      AudioObjectRemovePropertyListenerBlock(object, &address, .main, listener)
    }
    listeners.removeAll()
  }
}

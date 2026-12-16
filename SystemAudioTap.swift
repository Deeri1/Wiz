// Adapted from daformat/subtitles at dfe4b08. See Subtitles-LICENSE.
import AudioToolbox
import CoreAudio
import Foundation

enum TapError: Error, CustomStringConvertible {
  case unsupportedOS
  case coreAudio(String, OSStatus)
  case notPrepared

  var description: String {
    switch self {
    case .unsupportedOS:
      return "process taps require macOS 14.2 or later"
    case .notPrepared:
      return "start() called before prepare()"
    case let .coreAudio(what, status):
      let bytes = withUnsafeBytes(of: status.bigEndian) { Array($0) }
      let cc =
        bytes.allSatisfy { $0 >= 32 && $0 < 127 }
        ? " ('" + String(bytes.map { Character(UnicodeScalar($0)) }) + "')" : ""
      return "\(what) failed: \(status)\(cc)"
    }
  }
}

/// Format actually delivered to the capture callback.
struct TapFormat: Equatable {
  let sampleRate: Double
  let channels: UInt32
  let isInterleaved: Bool
}

final class SystemAudioTap {
  private var tapID = AudioObjectID(kAudioObjectUnknown)
  private var tapDescription: CATapDescription?
  private var aggID = AudioObjectID(kAudioObjectUnknown)
  private var procID: AudioDeviceIOProcID?
  private(set) var format = TapFormat(sampleRate: 48000, channels: 1, isInterleaved: true)
  private let onAudio: (UnsafePointer<Float>, Int) -> Void

  init(onAudio: @escaping (UnsafePointer<Float>, Int) -> Void) {
    self.onAudio = onAudio
  }

  // MARK: - property helpers

  private static func address(
    _ selector: AudioObjectPropertySelector,
    _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
  )
    -> AudioObjectPropertyAddress
  {
    AudioObjectPropertyAddress(
      mSelector: selector, mScope: scope,
      mElement: kAudioObjectPropertyElementMain)
  }

  // A tap-only aggregate has no physical input streams. In particular, an
  // AirPods profile switch cannot put a headset mic before the desktop tap.
  static func aggregateDescription(tap: UUID) -> [String: Any] {
    [
      kAudioAggregateDeviceNameKey: "Wiz Capture",
      kAudioAggregateDeviceUIDKey: UUID().uuidString,
      kAudioAggregateDeviceIsPrivateKey: true,
      kAudioAggregateDeviceIsStackedKey: false,
      kAudioAggregateDeviceTapAutoStartKey: true,
      kAudioAggregateDeviceTapListKey: [
        [
          kAudioSubTapDriftCompensationKey: true,
          kAudioSubTapUIDKey: tap.uuidString,
        ]
      ],
    ]
  }

  func prepare() throws -> TapFormat {
    if tapDescription != nil { return format }
    let desc = CATapDescription(monoGlobalTapButExcludeProcesses: [])
    desc.uuid = UUID()
    desc.muteBehavior = .unmuted  // the user still hears their audio
    desc.isPrivate = true
    tapDescription = desc

    let err = AudioHardwareCreateProcessTap(desc, &tapID)
    guard err == noErr else { throw TapError.coreAudio("AudioHardwareCreateProcessTap", err) }

    let aggDescription = Self.aggregateDescription(tap: desc.uuid)
    var status = AudioHardwareCreateAggregateDevice(aggDescription as CFDictionary, &aggID)
    guard status == noErr else {
      throw TapError.coreAudio("AudioHardwareCreateAggregateDevice", status)
    }

    // The aggregate's input stream is the format delivered to our IOProc.
    var asbd = AudioStreamBasicDescription()
    var size = UInt32(MemoryLayout.size(ofValue: asbd))
    var addr = Self.address(kAudioDevicePropertyStreamFormat, kAudioObjectPropertyScopeInput)
    status = AudioObjectGetPropertyData(aggID, &addr, 0, nil, &size, &asbd)
    if status != noErr || asbd.mSampleRate == 0 || asbd.mChannelsPerFrame == 0 {
      addr = Self.address(kAudioTapPropertyFormat)
      size = UInt32(MemoryLayout.size(ofValue: asbd))
      status = AudioObjectGetPropertyData(tapID, &addr, 0, nil, &size, &asbd)
    }
    guard status == noErr, asbd.mSampleRate > 0, asbd.mChannelsPerFrame > 0,
      asbd.mBitsPerChannel == 32, asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0
    else { throw TapError.coreAudio("get tap audio format", status) }
    format = TapFormat(
      sampleRate: asbd.mSampleRate, channels: asbd.mChannelsPerFrame,
      isInterleaved: asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0)
    return format
  }

  func start() throws {
    guard tapDescription != nil, aggID != kAudioObjectUnknown else { throw TapError.notPrepared }
    guard procID == nil else { return }
    var err: OSStatus = noErr

    // Read the first audio buffer from the global tap.
    let sink = onAudio
    err = AudioDeviceCreateIOProcIDWithBlock(&procID, aggID, nil) { _, input, _, _, _ in
      let abl = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
      for buffer in abl.prefix(1) {
        guard let data = buffer.mData else { continue }
        let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
        if count > 0 {
          sink(data.assumingMemoryBound(to: Float.self), count)
        }
      }
    }
    guard err == noErr else {
      throw TapError.coreAudio("AudioDeviceCreateIOProcIDWithBlock", err)
    }

    err = AudioDeviceStart(aggID, procID)
    guard err == noErr else { throw TapError.coreAudio("AudioDeviceStart", err) }
  }

  @discardableResult
  func stop() -> Bool {
    var ok = true
    func check(_ what: String, _ status: OSStatus) -> Bool {
      guard status != noErr else { return true }
      ok = false
      FileHandle.standardError.write(
        "tap teardown: \(what) failed (\(status))\n".data(using: .utf8)!)
      return false
    }

    if let procID {
      _ = check("AudioDeviceStop", AudioDeviceStop(aggID, procID))
      // Only forget the IOProc once it is genuinely gone.
      if check("AudioDeviceDestroyIOProcID", AudioDeviceDestroyIOProcID(aggID, procID)) {
        self.procID = nil
      }
    }
    if aggID != kAudioObjectUnknown,
      check("AudioHardwareDestroyAggregateDevice", AudioHardwareDestroyAggregateDevice(aggID))
    {
      aggID = AudioObjectID(kAudioObjectUnknown)
    }
    if tapID != kAudioObjectUnknown,
      check("AudioHardwareDestroyProcessTap", AudioHardwareDestroyProcessTap(tapID))
    {
      tapID = AudioObjectID(kAudioObjectUnknown)
    }
    tapDescription = nil
    return ok
  }

  deinit { stop() }
}

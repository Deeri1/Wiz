// Adapted from daformat/subtitles at dfe4b08. See Subtitles-LICENSE.
import AppKit
import AudioToolbox
import CoreAudio
import Foundation

enum TapError: Error, CustomStringConvertible {
    case unsupportedOS
    case coreAudio(String, OSStatus)
    case noOutputDevice
    case notPrepared

    var description: String {
        switch self {
        case .unsupportedOS:
            return "process taps require macOS 14.2 or later"
        case .noOutputDevice:
            return "no default output device"
        case .notPrepared:
            return "start() called before prepare()"
        case let .coreAudio(what, status):
            let bytes = withUnsafeBytes(of: status.bigEndian) { Array($0) }
            let cc = bytes.allSatisfy { $0 >= 32 && $0 < 127 }
                ? " ('" + String(bytes.map { Character(UnicodeScalar($0)) }) + "')" : ""
            return "\(what) failed: \(status)\(cc)"
        }
    }
}

/// Audio format the tap delivers. Spike 0B measured 48 kHz / 2 ch / f32 packed,
/// 512 frames (~10.7 ms) per callback.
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
    private(set) var format = TapFormat(sampleRate: 48000, channels: 2, isInterleaved: true)
    private let onAudio: (UnsafePointer<Float>, Int) -> Void

    init(onAudio: @escaping (UnsafePointer<Float>, Int) -> Void) {
        self.onAudio = onAudio
    }

    // MARK: - property helpers

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal)
        -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func cfString(_ obj: AudioObjectID,
                                 _ selector: AudioObjectPropertySelector) -> String? {
        var addr = address(selector)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var value: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(obj, &addr, 0, nil, &size, &value) == noErr,
              let s = value?.takeRetainedValue() else { return nil }
        return s as String
    }

    private static func defaultOutputUID() throws -> String {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice)
        let err = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                             &addr, 0, nil, &size, &device)
        guard err == noErr else { throw TapError.coreAudio("get default output device", err) }
        guard let uid = cfString(device, kAudioDevicePropertyDeviceUID) else {
            throw TapError.noOutputDevice
        }
        return uid
    }

    // MARK: - process enumeration

    func prepare() throws -> TapFormat {
        if tapDescription != nil { return format }
        let desc = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        desc.uuid = UUID()
        desc.muteBehavior = .unmuted // the user still hears their audio
        desc.isPrivate = true
        tapDescription = desc

        let err = AudioHardwareCreateProcessTap(desc, &tapID)
        guard err == noErr else { throw TapError.coreAudio("AudioHardwareCreateProcessTap", err) }

        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var fmtAddr = Self.address(kAudioTapPropertyFormat)
        let ferr = AudioObjectGetPropertyData(tapID, &fmtAddr, 0, nil, &size, &asbd)
        guard ferr == noErr else { throw TapError.coreAudio("get tap format", ferr) }
        format = TapFormat(
            sampleRate: asbd.mSampleRate,
            channels: asbd.mChannelsPerFrame,
            isInterleaved: (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) == 0)
        return format
    }

    /// Builds the aggregate device and starts IO. `prepare()` must have run first.
    func start() throws {
        guard let desc = tapDescription else { throw TapError.notPrepared }
        // Already running. Stacking a second aggregate on one tap leaks the first
        // device and its IOProc the same way — see `prepare()`.
        guard procID == nil, aggID == kAudioObjectUnknown else { return }
        let outputUID = try Self.defaultOutputUID()
        var err: OSStatus = noErr

        // Private aggregate device so it never shows up in Sound settings.
        let aggDescription: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Wiz Capture",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapDriftCompensationKey: true,
                kAudioSubTapUIDKey: desc.uuid.uuidString,
            ]],
        ]
        err = AudioHardwareCreateAggregateDevice(aggDescription as CFDictionary, &aggID)
        guard err == noErr else {
            throw TapError.coreAudio("AudioHardwareCreateAggregateDevice", err)
        }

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
           check("AudioHardwareDestroyAggregateDevice", AudioHardwareDestroyAggregateDevice(aggID)) {
            aggID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != kAudioObjectUnknown,
           check("AudioHardwareDestroyProcessTap", AudioHardwareDestroyProcessTap(tapID)) {
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
        tapDescription = nil
        return ok
    }

    deinit { stop() }
}

import AVFoundation
import CoreML

// One stateful 16 kHz detector per input. Its 32 ms windows share 64 samples
// of context. We keep the original PCM, including soft consonants, for ASR.
private final class Silero {
  let model: MLModel
  private let audio: MLMultiArray
  private var hidden: MLMultiArray
  private var cell: MLMultiArray

  init() throws {
    audio = try MLMultiArray(shape: [1, 576], dataType: .float32)
    hidden = try MLMultiArray(shape: [1, 128], dataType: .float32)
    cell = try MLMultiArray(shape: [1, 128], dataType: .float32)
    let bundle = Bundle.main
    let url =
      bundle.bundleURL.pathExtension == "app"
      ? bundle.bundleURL.appendingPathComponent("Contents/Resources/Silero.mlmodelc")
      : URL(fileURLWithPath: "Resources/Silero.mlmodelc")
    let config = MLModelConfiguration()
    config.computeUnits = .cpuOnly
    model = try MLModel(contentsOf: url, configuration: config)
    reset()
  }

  func reset() {
    for a in [audio, hidden, cell] {
      a.dataPointer.assumingMemoryBound(to: Float.self).update(repeating: 0, count: a.count)
    }
  }

  func probability(_ samples: UnsafePointer<Int16>) throws -> Float {
    let p = audio.dataPointer.assumingMemoryBound(to: Float.self)
    for i in 0..<512 { p[64 + i] = Float(samples[i]) / 32768 }
    let input = try MLDictionaryFeatureProvider(dictionary: [
      "audio_input": audio, "hidden_state": hidden, "cell_state": cell,
    ])
    let out = try model.prediction(from: input)
    guard let h = out.featureValue(for: "new_hidden_state")?.multiArrayValue,
      let c = out.featureValue(for: "new_cell_state")?.multiArrayValue,
      let score = out.featureValue(for: "vad_output")?.multiArrayValue
    else {
      throw Problem("Voice detector returned no score.")
    }
    hidden = h
    cell = c
    p.update(from: p + 512, count: 64)
    return score[0].floatValue
  }
}

final class VoiceGate {
  static let lookback = 8000
  static let tail = 32000
  private let format: AVAudioFormat
  private let detector: Silero
  private var previous = [Int16]()
  private var partial = [Int16]()
  private var remaining = 0
  private var quiet = 0
  private(set) var predictions = 0
  private(set) var openings = 0
  var active: Bool { remaining > 0 }

  init(format: AVAudioFormat) throws {
    guard format.commonFormat == .pcmFormatInt16, format.sampleRate == 16000,
      format.channelCount == 1
    else { throw Problem("Voice detection needs 16 kHz mono audio.") }
    self.format = format
    detector = try Silero()
    partial.reserveCapacity(1536)
    previous.reserveCapacity(Self.lookback)
  }

  func process(_ buffer: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer? {
    guard let samples = buffer.int16ChannelData?[0] else { return nil }
    partial.append(contentsOf: UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)))
    guard partial.count >= 512 else { return nil }
    var emitted = [Int16]()
    let complete = partial.count / 512 * 512
    try partial.withUnsafeBufferPointer { raw in
      for offset in stride(from: 0, to: complete, by: 512) {
        let start = raw.baseAddress! + offset
        let frame = UnsafeBufferPointer(start: start, count: 512)
        // Reject digital silence and sub-quantization noise before running Core ML.
        let audible = frame.contains { $0.magnitude > 2 }
        var speech = false
        if audible {
          quiet = 0
          predictions += 1
          speech = try detector.probability(start) >= (active ? 0.22 : 0.38)
        } else {
          quiet += 1
          if quiet == 8 { detector.reset() }
        }
        if speech {
          if !active {
            openings += 1
            emitted += previous
            previous.removeAll(keepingCapacity: true)
          }
          remaining = Self.tail
        }
        if active {
          emitted.append(contentsOf: frame)
          remaining = max(0, remaining - 512)
        } else if audible || !previous.isEmpty {
          if quiet >= 16 {
            previous.removeAll(keepingCapacity: true)
          } else {
            let excess = previous.count + 512 - Self.lookback
            if excess > 0 { previous.removeFirst(excess) }
            previous.append(contentsOf: frame)
          }
        }
      }
    }
    partial.removeFirst(complete)
    guard !emitted.isEmpty,
      let output = AVAudioPCMBuffer(
        pcmFormat: format,
        frameCapacity: AVAudioFrameCount(emitted.count))
    else { return nil }
    output.frameLength = output.frameCapacity
    output.int16ChannelData![0].update(from: emitted, count: emitted.count)
    return output
  }
}

// Owned by one serial audio callback. A running output process can still
// be silent, so examine the signal before copying it off the audio thread.
final class CaptureActivity: @unchecked Sendable {
  var tailSamples: Int
  private var remaining = 0
  init(rate: Double) { tailSamples = Int(rate) * 4 }
  func forward(_ samples: UnsafePointer<Float>, count: Int) -> Bool {
    if UnsafeBufferPointer(start: samples, count: count).contains(where: { $0 != 0 }) {
      remaining = tailSamples
      return true
    }
    guard remaining > 0 else { return false }
    remaining = max(0, remaining - count)
    return true
  }
}

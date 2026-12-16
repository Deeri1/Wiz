import AVFoundation

@main struct VoiceTest {
  static func main() throws {
    let input = try AVAudioFile(
      forReading: URL(fileURLWithPath: CommandLine.arguments[1]),
      commonFormat: .pcmFormatInt16, interleaved: false)
    let format = input.processingFormat
    let speech = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: UInt32(input.length))!
    try input.read(into: speech)
    let spoken = Array(
      UnsafeBufferPointer(start: speech.int16ChannelData![0], count: Int(speech.frameLength)))
    let gate = try VoiceGate(format: format)
    let frame = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512)!
    frame.frameLength = 512
    var received = [Int16]()
    func feed(_ samples: [Int16]) throws {
      for i in stride(from: 0, through: samples.count - 512, by: 512) {
        samples.withUnsafeBufferPointer {
          frame.int16ChannelData![0].update(from: $0.baseAddress! + i, count: 512)
        }
        if let result = try gate.process(frame) {
          received += UnsafeBufferPointer(
            start: result.int16ChannelData![0], count: Int(result.frameLength))
        }
      }
    }
    let silence = [Int16](repeating: 0, count: 512 * 160)
    try feed(silence)
    precondition(gate.predictions == 0 && received.isEmpty)
    var seed: UInt32 = 71
    let noise = (0..<512 * 80).map { _ -> Int16 in
      seed = seed &* 1_664_525 &+ 1_013_904_223
      return Int16(Int(seed % 601) - 300)
    }
    try feed(noise)
    try feed(silence)
    let music = (0..<46080).map { i -> Int16 in
      let a = 2000.0 * sin(Double(i) * 0.104)
      let b = 3000.0 * sin(Double(i) * 0.156)
      return Int16(a+b)
    }
    try feed(music)
    precondition(received.isEmpty)
    try feed(spoken)
    try feed(silence)
    precondition(gate.openings == 1 && !gate.active)
    // The speech prefix must survive, with up to 500 ms of earlier sound.
    let prefix = Array(spoken.prefix(2048))
    precondition((0...VoiceGate.lookback).contains { received.dropFirst($0).starts(with: prefix) })
    received.removeAll()
    try feed(spoken.map { $0 / 20 })
    try feed(silence)
    precondition(!received.isEmpty && gate.openings == 2 && !gate.active)
    let activity = CaptureActivity(rate: 16000)
    let zero = [Float](repeating: 0, count: 512)
    precondition(!activity.forward(zero, count: 512))
    precondition(activity.forward([0.001], count: 1))
    precondition(activity.forward(zero, count: 512))
    print("Voice detection, standby, quiet speech, pre-roll, and resume passed")
  }
}

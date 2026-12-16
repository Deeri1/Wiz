import AVFoundation
import Speech

// Regression: four seconds of instrumental audio, then a voice over the
// continuing accompaniment. Neither setting may gate the desktop stream.
@main struct MusicTest {
  @MainActor static func main() async throws {
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[1]))
    let rate = Int(file.processingFormat.sampleRate)
    let buffer = AVAudioPCMBuffer(
      pcmFormat: file.processingFormat, frameCapacity: UInt32(file.length))!
    try file.read(into: buffer)
    let voice = buffer.floatChannelData![0]
    let channels = [true, false].map {
      Channel(mode: .balanced, source: .mac, filterMicrophone: $0)
    }
    var results = ["", ""]
    for (i, channel) in channels.enumerated() {
      precondition(!channel.speechDetection)
      try await channel.listen(
        rate: Double(rate),
        result: { frame in
          if !frame.commit.isEmpty { results[i] += " " + frame.commit }
        }, failure: { fatalError($0.localizedDescription) })
    }
    let intro = 4 * rate
    let end = intro + Int(buffer.frameLength)
    let block = rate / 50
    let notes = [220.0, 261.63, 329.63, 293.66]
    for j in stride(from: 0, to: end + 3 * rate, by: block) {
      var samples = [Float](repeating: 0, count: block)
      for k in 0..<block where j + k < end {
        let index = j + k
        let phase = Double(index % rate) / Double(rate)
        let t = 2 * Double.pi * notes[(index / rate) % notes.count] * phase
        let music = (0.032 * sin(t) + 0.016 * sin(t * 1.5)) * exp(-1.5 * phase)
        samples[k] = Float(music) + (index >= intro ? voice[index - intro] : 0)
      }
      for channel in channels { channel.raw.continuation.yield(samples) }
      try await Task.sleep(for: .milliseconds(20))
    }
    for c in channels { c.raw.continuation.finish() }
    for c in channels {
      await c.tasks.first?.value
      try await c.analyzer.finalizeAndFinishThroughEndOfInput()
      for task in c.tasks { await task.value }
      c.stop()
    }
    for result in results {
      print(result)
      precondition(result.lowercased().contains("the quick brown fox"))
    }
  }
}

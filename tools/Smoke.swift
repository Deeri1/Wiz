import AVFoundation
import Speech

@main struct Test {
  static func main() async throws {
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[1]))
    let buf = AVAudioPCMBuffer(
      pcmFormat: file.processingFormat, frameCapacity: UInt32(file.length))!
    try file.read(into: buf)
    let mode: Recognition =
      CommandLine.arguments.contains("--fast")
      ? .fast : CommandLine.arguments.contains("--balanced") ? .balanced : .accurate
    let channels = [
      Channel(mode: mode, source: .mac, filterMicrophone: true),
      Channel(mode: mode, source: .microphone, filterMicrophone: true)
    ]
    precondition(!channels[0].speechDetection && channels[1].speechDetection)
    for (i, c) in channels.enumerated() {
      try await c.listen(
        rate: file.processingFormat.sampleRate, result: { print(i, $0.text, !$0.commit.isEmpty) },
        failure: { print($0) }
      )
    }
    for j in 0..<Int(buf.frameLength) / 1024 + 65 {
      let samples =
        j < Int(buf.frameLength) / 1024
        ? Array(UnsafeBufferPointer(start: buf.floatChannelData![0] + j * 1024, count: 1024))
        : [Float](repeating: 0, count: 1024)
      for c in channels { c.raw.continuation.yield(samples) }
      try await Task.sleep(for: .milliseconds(42))
    }
    for c in channels { c.raw.continuation.finish() }
    for c in channels {
      await c.tasks.first?.value
      try await c.analyzer.finalizeAndFinishThroughEndOfInput()
      for task in c.tasks { await task.value }
      c.stop()
    }
  }
}

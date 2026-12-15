import AVFoundation

@main struct Latency {
  @MainActor static func main() async throws {
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[1]))
    let rate = file.processingFormat.sampleRate
    let buf = AVAudioPCMBuffer(
      pcmFormat: file.processingFormat, frameCapacity: UInt32(file.length))!
    try file.read(into: buf)
    let audio = Array(
      UnsafeBufferPointer(start: buf.floatChannelData![0], count: Int(buf.frameLength)))
    guard let onset = audio.firstIndex(where: { abs($0) > 0.003 }) else {
      throw Problem("No speech sample")
    }
    let channel = Channel(
      mode: CommandLine.arguments.contains("--fast")
        ? .fast : CommandLine.arguments.contains("--balanced") ? .balanced : .accurate)
    let now = { ProcessInfo.processInfo.systemUptime }
    var start = now()
    var cpu = clock()
    try await channel.listen(
      rate: rate,
      result: { frame in
        print(
          Int((now() - start - Double(onset) / rate) * 1000), frame.commit.isEmpty ? "P" : "F",
          frame.text)
      }, failure: { print("ERROR", $0) })
    let block = 512
    let padded = audio + [Float](repeating: 0, count: Int(rate * 1.7))
    let frames = stride(from: 0, through: padded.count - block, by: block).map {
      Array(padded[$0..<($0 + block)])
    }
    cpu = clock()
    start = now()
    for (i, frame) in frames.enumerated() {
      let remaining = Double((i + 1) * block) / rate - (now() - start)
      if remaining > 0 { try await Task.sleep(nanoseconds: UInt64(remaining * 1e9)) }
      channel.raw.continuation.yield(frame)
    }
    print("CPU", Double(clock() - cpu) / Double(CLOCKS_PER_SEC))
    channel.stop()
  }
}

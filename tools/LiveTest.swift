import CoreAudio
import Foundation

@main struct LiveTest {
  @MainActor static func main() async throws {
    let gate = CaptureActivity(rate: 48000)
    let quiet = [Float](repeating: 0, count: 480)
    precondition(!gate.forward(quiet, count: quiet.count))
    precondition(gate.forward([0.000001], count: 1))
    for _ in 0..<400 { precondition(gate.forward(quiet, count: quiet.count)) }
    precondition(!gate.forward(quiet, count: quiet.count))
    precondition(gate.forward([0.000001], count: 1))
    precondition(gate.forward(quiet, count: quiet.count))

    let sample =
      String(repeating: "Read this phrase and keep the last word visible. ", count: 10) + "End"
    var layout = CaptionLayout()
    for size in [14.0, 23, 40] {
      for width in [360.0, 680, 1200] {
        for recent in 0...1 {
          let both = layout.rows(
            lines: [sample, sample], pending: ["End", "End"], width: width,
            size: size, height: 190, combined: true, recent: recent)
          precondition(both.count == 3 && both.filter(\.showsIcon).count == 2)
          precondition(both.filter { $0.id.source == recent }.count == 2)
          precondition(both.filter { $0.pending == "End" }.count == 2)
          for suffix in [" and", " and more", " corrected", " 👋", ""] {
            var cold = CaptionLayout()
            let lines = [sample + suffix, sample]
            let cached = layout.rows(lines: lines, pending: [suffix, ""], width: width,
              size: size, height: 190, combined: true, recent: recent)
            precondition(cached == cold.rows(lines: lines, pending: [suffix, ""], width: width,
              size: size, height: 190, combined: true, recent: recent))
          }
          let one = layout.rows(
            lines: [sample, ""], pending: ["", ""], width: width, size: size,
            height: 52, combined: false, recent: 0)
          precondition(one.count <= 2 && one.last!.text.hasSuffix("End"))
        }
      }
    }
    for family in ["Mono", "System", "Helvetica", "Rounded"] {
      for limit in 1...6 {
        let rows = layout.rows(lines: [sample, ""], pending: ["End", ""], width: 420,
          size: 24, height: 1000, combined: false, recent: 0, family: family, limit: limit)
        precondition(rows.count == limit && rows.last?.pending == "End")
        let both = layout.rows(lines: [sample, sample], pending: ["", ""], width: 420,
          size: 24, height: 1000, combined: true, recent: 1, family: family, limit: limit)
        precondition(both.count == max(2,limit) && both.filter(\.showsIcon).count == 2)
      }
    }
    let inputs = [Microphone(id: 42, uid: "usb", name: "USB")]
    precondition(Microphone.resolve(uid: nil, system: 9, devices: inputs) == 9)
    precondition(Microphone.resolve(uid: "usb", system: 9, devices: inputs) == 42)
    precondition(Microphone.resolve(uid: "usb", system: 9, devices: []) == 0)
    let returned = [Microphone(id: 88, uid: "usb", name: "USB")]
    precondition(Microphone.resolve(uid: "usb", system: 9, devices: returned) == 88)
    precondition(AudioRoute.current(mode: 0, microphoneUID: "missing").input == nil)
    precondition(AudioRoute.current(mode: 2, microphoneUID: "missing").input == 0)
    for device in Microphone.available() {
      precondition(AudioRoute.current(mode: 1, microphoneUID: device.uid).input == device.id)
    }
    let route = AudioRoute.current(mode: 2)
    precondition(
      AudioRoute.current(mode: 0).input == nil && AudioRoute.current(mode: 1).output == nil)
    precondition(AudioRoute(input: nil, output: 1).ready)
    precondition(!AudioRoute(input: 0, output: 1).ready)
    let tapID = UUID()
    let aggregate = SystemAudioTap.aggregateDescription(tap: tapID)
    precondition(aggregate[kAudioAggregateDeviceSubDeviceListKey] == nil)
    precondition(aggregate[kAudioAggregateDeviceMainSubDeviceKey] == nil)
    let taps = aggregate[kAudioAggregateDeviceTapListKey] as! [[String: Any]]
    precondition(taps.count == 1 && taps[0][kAudioSubTapUIDKey] as? String == tapID.uuidString)
    let monitor = RouteMonitor()
    var count = 0
    var events = [AudioRoute]()
    monitor.watch(mode: 2) { events.append($0) }
    let offline = AudioRoute(input: 0, output: 0)
    let replacement = AudioRoute(input: 9234, output: 8876)
    monitor.changed(route)
    monitor.changed(offline)
    monitor.changed(offline)
    monitor.changed(replacement)
    monitor.changed(replacement)
    precondition(events == (route == offline ? [replacement] : [offline, replacement]))
    var duplex = replacement
    duplex.outputRate = 24000
    duplex.outputChannels = 1
    monitor.changed(duplex)
    monitor.changed(duplex)
    precondition(events.suffix(2).elementsEqual([replacement, duplex]))
    for _ in 0..<5 { monitor.settle { count += 1 } }
    try await Task.sleep(for: .milliseconds(600))
    precondition(count == 1)
    monitor.settle { count += 1 }
    monitor.cancel()
    monitor.changed(offline)
    precondition(events.last == duplex)
    try await Task.sleep(for: .milliseconds(550))
    precondition(count == 1)
    print(
      "Silence, wrapping and device notification checks passed. Both devices available", route.ready
    )
  }
}

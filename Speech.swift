import AVFoundation
import Speech

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

// Keep a full silence tail for sentence finalization. Skip only digital zero,
// so even quiet microphone speech passes through without a noise threshold.
struct SilenceGate {
    let limit: Int
    private var silentFrames = 0
    init(rate: Double) { limit = Int(rate * 4) }
    mutating func accepts(_ samples: [Float]) -> Bool {
        if samples.contains(where: { $0 != 0 }) {
            silentFrames = 0
            return true
        }
        guard silentFrames < limit else { return false }
        silentFrames += samples.count
        return true
    }
}

final class Channel: @unchecked Sendable {
    let raw = AsyncStream<[Float]>.makeStream(bufferingPolicy: .bufferingNewest(256))
    let input = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(80))
    let mode: Recognition
    let speechDetection: Bool
    let modules: [any SpeechModule]
    enum Source { case mac, microphone }
    init(mode: Recognition, source: Source = .mac, filterMicrophone: Bool = false) {
        // Singing over music can remain below a speech-only detector's threshold.
        // Always deliver Mac playback, including the lead-in, to the recognizers.
        self.speechDetection = source == .microphone && filterMicrophone
        self.mode = mode
        let english = Locale(identifier:"en_US")
        var list = [any SpeechModule]()
        if mode != .accurate {
            list.append(DictationTranscriber(locale:english, contentHints:[],
                transcriptionOptions:[.punctuation],
                reportingOptions:[.volatileResults,.frequentFinalization], attributeOptions:[]))
        }
        if mode != .fast {
            list.append(SpeechTranscriber(locale:english,preset:.progressiveTranscription))
        }
        modules = list
    }
    lazy var analyzer = SpeechAnalyzer(modules:modules)
    var tasks = [Task<Void,Never>]()
    var tap: SystemAudioTap?
    var engine: AVAudioEngine?
    var stride = 1

    func prepareCapture(mic: Bool, input: AudioDeviceID? = nil) throws -> Double {
        let stream = raw.continuation
        if mic {
            let audio = AVAudioEngine()
            let node = audio.inputNode
            if let input {
                guard let unit = node.audioUnit else { throw Problem("Microphone input is unavailable.") }
                try Microphone.select(input,on:unit)
            }
            let format = node.inputFormat(forBus:0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw Problem("No microphone available.") }
            let activity = CaptureActivity(rate:format.sampleRate)
            node.installTap(onBus:0, bufferSize:1024, format:format) { buffer,_ in
                if let p = buffer.floatChannelData?[0], activity.forward(p,count:Int(buffer.frameLength)) {
                    stream.yield(Array(UnsafeBufferPointer(start:p,count:Int(buffer.frameLength))))
                }
            }
            engine = audio
            return format.sampleRate
        }
        let activity = CaptureActivity(rate:48000)
        let device = SystemAudioTap { [weak self] p,n in
            guard let self, activity.forward(p,count:n) else { return }
            if self.stride == 1 { stream.yield(Array(UnsafeBufferPointer(start:p,count:n))) }
            else {
                var samples = [Float](repeating:0,count:n/self.stride)
                for i in samples.indices {
                    let j = i*self.stride
                    samples[i] = (p[j]+p[j+1])*0.5
                }
                stream.yield(samples)
            }
        }
        tap = device
        let format = try device.prepare()
        stride = format.isInterleaved ? Int(format.channels) : 1
        activity.tailSamples = Int(format.sampleRate) * 4 * stride
        return format.sampleRate
    }

    func listen(rate:Double, result:@escaping @MainActor (Caption)->Void,
                failure:@escaping @MainActor (Error)->Void) async throws {
        if let request = try await AssetInventory.assetInstallationRequest(supporting:modules) {
            try await request.downloadAndInstall()
        }
        try Task.checkCancellation()
        guard let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith:modules),
              let source = AVAudioFormat(standardFormatWithSampleRate:rate,channels:1),
              let converter = AVAudioConverter(from:source,to:target) else { throw Problem("Unsupported audio format.") }
        converter.primeMethod = .none
        let detector = speechDetection ? try VoiceGate(format:target) : nil
        let recognizer = analyzer
        let sequence = input.stream
        try Task.checkCancellation()
        let output = input.continuation
        // About two 512-frame callbacks at 48 kHz in low-latency mode.
        let minimumFrames = Int(rate / (mode == .accurate ? 16 : 50))
        tasks.append(Task.detached { [chunks = raw.stream] in
            var batch = [Float]()
            batch.reserveCapacity(minimumFrames + 1024)
            var gate = SilenceGate(rate:rate)
            var reusable: AVAudioPCMBuffer?
            var started = false
            defer { output.finish() }
            for await chunk in chunks {
                guard gate.accepts(chunk) else { continue }
                batch += chunk
                guard batch.count >= minimumFrames else { continue }
                let n = AVAudioFrameCount(batch.count)
                if (reusable?.frameCapacity ?? 0) < n {
                    reusable = AVAudioPCMBuffer(pcmFormat:source,frameCapacity:n)
                }
                guard let src = reusable,
                      let dst = AVAudioPCMBuffer(pcmFormat:target,frameCapacity:AVAudioFrameCount(ceil(Double(n)*target.sampleRate/rate))+8) else { continue }
                src.frameLength = n
                src.floatChannelData![0].update(from:batch,count:Int(n))
                batch.removeAll(keepingCapacity:true)
                var supplied = false
                var error:NSError?
                converter.convert(to:dst,error:&error) { _, status in
                    if supplied { status.pointee = .noDataNow; return nil }
                    supplied = true
                    status.pointee = .haveData
                    return src
                }
                if let error { await failure(error); return }
                guard dst.frameLength > 0 else { continue }
                do {
                    let accepted: AVAudioPCMBuffer
                    if let detector {
                        guard let speech = try detector.process(dst) else { continue }
                        accepted = speech
                    } else { accepted = dst }
                    if !started {
                        try Task.checkCancellation()
                        try await recognizer.prepareToAnalyze(in:target)
                        try Task.checkCancellation()
                        try await recognizer.start(inputSequence:sequence)
                        started = true
                    }
                    output.yield(AnalyzerInput(buffer:accepted))
                } catch {
                    if !Task.isCancelled { await failure(error) }
                    return
                }
            }
        })
        let balanced = mode == .balanced
        let merger = MergeSession()
        for module in modules {
            tasks.append(Task {
                do {
                    if let module = module as? DictationTranscriber {
                        for try await item in module.results {
                            await merger.deliver(item.text,true,item.isFinal,item.range,balanced,result)
                        }
                    } else if let module = module as? SpeechTranscriber {
                        for try await item in module.results {
                            await merger.deliver(item.text,false,item.isFinal,item.range,balanced,result)
                        }
                    }
                } catch { if !Task.isCancelled { await failure(error) } }
            })
        }

    }

    func stop() {
        tap?.stop()
        engine?.stop()
        engine?.inputNode.removeTap(onBus:0)
        raw.continuation.finish()
        input.continuation.finish()
        tasks.forEach { $0.cancel() }
        Task { [analyzer] in await analyzer.cancelAndFinishNow() }
    }
}

private final class MergeSession: @unchecked Sendable {
    @MainActor private var state = Reconciler()
    @MainActor private var refresh: Task<Void,Never>?
    @MainActor func deliver(_ value:AttributedString,_ fast:Bool,_ final:Bool,_ range:CMTimeRange,
                            _ balanced:Bool,_ result:@escaping @MainActor (Caption)->Void) {
        let text = String(value.characters).trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if !balanced { result(.single(text,final:final)); return }
        if let frame = state.update(text,fast:fast,final:final,start:range.start.seconds,end:range.end.seconds) {
            // The speech engine often emits several partial prefixes in a
            // single burst. Display only the last review within one frame.
            refresh?.cancel()
            if fast || final {
                result(frame)
            } else {
                refresh = Task { @MainActor in
                    do { try await Task.sleep(for:.milliseconds(16)) } catch { return }
                    result(frame)
                }
            }
        }
    }
}

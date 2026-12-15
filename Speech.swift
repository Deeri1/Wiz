import AVFoundation
import Speech

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

final class Channel: @unchecked Sendable {
    let raw = AsyncStream<[Float]>.makeStream(bufferingPolicy: .bufferingNewest(256))
    let input = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(80))
    let module: any SpeechModule
    let fast: Bool

    init(fast: Bool = true) {
        self.fast = fast
        let english = Locale(identifier:"en_US")
        if fast {
            module = DictationTranscriber(locale:english, contentHints:[],
                transcriptionOptions:[.punctuation],
                reportingOptions:[.volatileResults,.frequentFinalization], attributeOptions:[])
        } else {
            module = SpeechTranscriber(locale:english, preset:.progressiveTranscription)
        }
    }
    lazy var analyzer = SpeechAnalyzer(modules:[module])
    var tasks = [Task<Void,Never>]()
    var tap: SystemAudioTap?
    var engine: AVAudioEngine?
    var stride = 1

    func prepareCapture(mic: Bool) throws -> Double {
        let stream = raw.continuation
        if mic {
            let audio = AVAudioEngine()
            let node = audio.inputNode
            let format = node.outputFormat(forBus:0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw Problem("No microphone available.") }
            node.installTap(onBus:0, bufferSize:1024, format:format) { buffer,_ in
                if let p = buffer.floatChannelData?[0] {
                    stream.yield(Array(UnsafeBufferPointer(start:p,count:Int(buffer.frameLength))))
                }
            }
            engine = audio
            return format.sampleRate
        }
        let device = SystemAudioTap { [weak self] p,n in
            guard let self else { return }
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
        return format.sampleRate
    }

    func listen(rate:Double, result:@escaping @MainActor (String,Bool)->Void,
                failure:@escaping @MainActor (Error)->Void) async throws {
        if let request = try await AssetInventory.assetInstallationRequest(supporting:[module]) {
            try await request.downloadAndInstall()
        }
        try Task.checkCancellation()
        guard let target = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith:[module]),
              let source = AVAudioFormat(standardFormatWithSampleRate:rate,channels:1),
              let converter = AVAudioConverter(from:source,to:target) else { throw Problem("Unsupported audio format.") }
        converter.primeMethod = .none
        try await analyzer.prepareToAnalyze(in:target)
        try Task.checkCancellation()
        let output = input.continuation
        // About two 512-frame callbacks at 48 kHz in low-latency mode.
        let minimumFrames = Int(rate / (fast ? 50 : 16))
        tasks.append(Task.detached { [chunks = raw.stream] in
            var batch = [Float]()
            for await chunk in chunks {
                batch += chunk
                guard batch.count >= minimumFrames else { continue }
                let n = AVAudioFrameCount(batch.count)
                guard let src = AVAudioPCMBuffer(pcmFormat:source,frameCapacity:n),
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
                if dst.frameLength > 0 { output.yield(AnalyzerInput(buffer:dst)) }
            }
            output.finish()
        })
        tasks.append(Task { [module] in
            do {
                if let module = module as? DictationTranscriber {
                    for try await item in module.results {
                        await result(String(item.text.characters).trimmingCharacters(in:.whitespacesAndNewlines),item.isFinal)
                    }
                } else if let module = module as? SpeechTranscriber {
                    for try await item in module.results {
                        await result(String(item.text.characters).trimmingCharacters(in:.whitespacesAndNewlines),item.isFinal)
                    }
                }
            } catch { if !Task.isCancelled { await failure(error) } }
        })
        try await analyzer.start(inputSequence:input.stream)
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

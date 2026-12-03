import AVFoundation

// The serial reader and audio render callback run on different threads.
final class StreamAudio {
    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode?
    private let lock = NSLock()
    private var ring = [Float](repeating: 0, count: 8192)
    private var read = 0, write = 0, fill = 0, prefill = 256
    private var primed = false
    func start(rate: Int) throws {
        stop()
        let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1)!
        prefill = rate / 25
        let source = AVAudioSourceNode(format: format) { [weak self] _, _, frames, list in
            let out = UnsafeMutableAudioBufferListPointer(list)[0].mData!.assumingMemoryBound(to: Float.self)
            guard let self = self else { out.initialize(repeating: 0, count: Int(frames)); return noErr }
            self.lock.lock()
            if !self.primed && self.fill >= self.prefill { self.primed = true }
            for i in 0..<Int(frames) {
                if self.primed && self.fill > 0 {
                    out[i] = self.ring[self.read]; self.read = (self.read + 1) & 8191; self.fill -= 1
                } else { out[i] = 0; self.primed = false }
            }
            self.lock.unlock()
            return noErr
        }
        node = source
        engine.attach(source); engine.connect(source, to: engine.mainMixerNode, format: format)
        try engine.start()
    }
    func append(_ samples: ArraySlice<UInt8>) {
        lock.lock(); defer { lock.unlock() }
        for sample in samples {
            if fill == 8192 { read = (read + 1) & 8191; fill -= 1 }
            ring[write] = Float(Int(sample) - 128) / 128
            write = (write + 1) & 8191; fill += 1
        }
    }
    func mute(_ muted: Bool) { engine.mainMixerNode.outputVolume = muted ? 0 : 1 }
    func stop() {
        engine.stop()
        if let source = node { engine.detach(source); node = nil }
        lock.lock(); read = 0; write = 0; fill = 0; primed = false; lock.unlock()
    }
}

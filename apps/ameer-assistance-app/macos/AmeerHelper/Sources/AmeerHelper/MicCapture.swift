import AVFoundation
import os

/// Microphone -> 16 kHz mono Float32 for the wake detector. Audio stays in
/// memory (a few hundred ms in the detector), is never written or sent.
final class MicCapture {
    private let log = Logger(subsystem: "com.nexa.ameer.helper", category: "mic")
    private var engine: AVAudioEngine?
    private var converter: AVAudioConverter?
    private let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1,
                                       interleaved: false)!
    private let queue: DispatchQueue
    private let sink: (UnsafeBufferPointer<Float>) -> Void
    private var configObserver: NSObjectProtocol?
    var onInterrupted: (() -> Void)?

    var isRunning: Bool { engine?.isRunning ?? false }

    /// `sink` is called on `queue` (serial).
    init(queue: DispatchQueue, sink: @escaping (UnsafeBufferPointer<Float>) -> Void) {
        self.queue = queue
        self.sink = sink
    }

    func start() throws {
        stop()
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw NSError(domain: "MicCapture", code: 1, userInfo: [NSLocalizedDescriptionKey: "no input device"])
        }
        guard let converter = AVAudioConverter(from: format, to: target) else {
            throw NSError(domain: "MicCapture", code: 2, userInfo: [NSLocalizedDescriptionKey: "no converter"])
        }
        self.converter = converter
        let target = self.target
        let ratio = target.sampleRate / format.sampleRate
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            let cap = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 64)
            guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: cap) else { return }
            var fed = false
            var err: NSError?
            converter.convert(to: out, error: &err) { _, status in
                if fed { status.pointee = .noDataNow; return nil }
                fed = true
                status.pointee = .haveData
                return buffer
            }
            guard err == nil, out.frameLength > 0, let ch = out.floatChannelData else { return }
            let samples = Array(UnsafeBufferPointer(start: ch[0], count: Int(out.frameLength)))
            self.queue.async { samples.withUnsafeBufferPointer { self.sink($0) } }
        }
        engine.prepare()
        try engine.start()
        self.engine = engine
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            self?.log.notice("audio configuration changed")
            self?.onInterrupted?()
        }
        log.notice("capture started: \(format.sampleRate, privacy: .public) Hz x\(format.channelCount, privacy: .public)")
    }

    func stop() {
        if let o = configObserver { NotificationCenter.default.removeObserver(o) }
        configObserver = nil
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        self.engine = nil
        converter = nil
        log.notice("capture stopped")
    }
}

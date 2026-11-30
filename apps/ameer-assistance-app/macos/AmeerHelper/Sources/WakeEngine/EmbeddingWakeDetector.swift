import Foundation

/// The two feature models, behind a protocol so the logic is testable.
public protocol WakeFeatures: AnyObject {
    /// Mel frames (rows of 32, already x/10+2) for int16-scale `samples`.
    func mel(_ samples: [Float]) throws -> [[Float]]
    /// One 96-value embedding from 76 mel frames.
    func embed(_ frames: [[Float]]) throws -> [Float]
}

/// Streaming wake-phrase detector, a port of Android
/// `EmbeddingWakeDetector.kt`: every 80 ms of 16 kHz mono audio produces
/// one embedding; the last 16 are scored by the head. A wake needs `hits`
/// consecutive windows at or above `threshold`, then a `refractory` pause.
/// Audio is only held in memory, never stored or sent. Not thread-safe:
/// feed it from one serial queue.
public final class EmbeddingWakeDetector {
    public static let sampleRate = 16_000
    public static let chunk = 1280      // 80 ms
    public static let context = 480     // 3 mel hops of left context
    public static let melWindow = 76

    private let features: WakeFeatures
    private let head: WakeHead
    public var threshold: Float
    private let hits: Int
    private let refractory: TimeInterval
    private let clock: () -> TimeInterval
    private let onWake: (Float) -> Void

    private var contextBuf = [Float](repeating: 0, count: context)
    private var haveContext = false
    private var mel: [[Float]] = []
    private var emb: [[Float]] = []
    private var pending = [Float](repeating: 0, count: chunk)
    private var pendingCount = 0
    private var run = 0
    private var best: Float = 0
    private var lastWakeAt: TimeInterval = -.greatestFiniteMagnitude / 2

    /// Latest window score (diagnostics only).
    public private(set) var lastScore: Float = 0
    /// Highest window score since the last `reset` (diagnostics only).
    public private(set) var maxScore: Float = 0
    /// Called with every window score (diagnostics and parity tests).
    public var onScore: ((Float) -> Void)?
    /// Chunks processed since the last reset (tests, diagnostics).
    public private(set) var chunksProcessed = 0

    public init(
        features: WakeFeatures,
        head: WakeHead,
        threshold: Float = 0.9,
        hits: Int = 2,
        refractory: TimeInterval = 3,
        clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        onWake: @escaping (Float) -> Void
    ) {
        self.features = features
        self.head = head
        self.threshold = threshold
        self.hits = hits
        self.refractory = refractory
        self.clock = clock
        self.onWake = onWake
    }

    /// Float samples in [-1, 1] at 16 kHz.
    public func accept(_ samples: UnsafeBufferPointer<Float>) throws {
        var i = 0
        let count = samples.count
        while i < count {
            let n = min(count - i, Self.chunk - pendingCount)
            for k in 0..<n { pending[pendingCount + k] = samples[i + k] }
            pendingCount += n
            i += n
            if pendingCount == Self.chunk {
                try process()
                pendingCount = 0
            }
        }
    }

    public func accept(_ samples: [Float]) throws {
        try samples.withUnsafeBufferPointer { try accept($0) }
    }

    public func reset() {
        mel.removeAll(keepingCapacity: true)
        emb.removeAll(keepingCapacity: true)
        haveContext = false
        pendingCount = 0; run = 0; best = 0
        maxScore = 0; chunksProcessed = 0
    }

    private func process() throws {
        chunksProcessed += 1
        // The feature models take int16-scale audio, with 480 samples of
        // left context so frame boundaries match the offline training.
        var input = [Float](repeating: 0, count: Self.context + Self.chunk)
        for k in 0..<Self.context { input[k] = contextBuf[k] }
        for k in 0..<Self.chunk { input[Self.context + k] = pending[k] * 32767 }
        for k in 0..<Self.context { contextBuf[k] = pending[Self.chunk - Self.context + k] * 32767 }
        if !haveContext {
            haveContext = true
            return // the first chunk has no context: skip it
        }
        mel.append(contentsOf: try features.mel(input))
        if mel.count > Self.melWindow { mel.removeFirst(mel.count - Self.melWindow) }
        if mel.count < Self.melWindow { return }
        emb.append(try features.embed(mel))
        if emb.count > WakeHead.window { emb.removeFirst(emb.count - WakeHead.window) }
        if emb.count < WakeHead.window { return }
        var flat = [Float]()
        flat.reserveCapacity(WakeHead.window * WakeHead.embedding)
        for e in emb { flat.append(contentsOf: e) }
        let s = head.score(flat)
        lastScore = s
        onScore?(s)
        if s > maxScore { maxScore = s }
        if s >= threshold {
            run += 1
            if s > best { best = s }
            if run >= hits {
                let now = clock()
                if now - lastWakeAt >= refractory {
                    lastWakeAt = now
                    onWake(best)
                }
                run = 0; best = 0
            }
        } else {
            run = 0; best = 0
        }
    }
}

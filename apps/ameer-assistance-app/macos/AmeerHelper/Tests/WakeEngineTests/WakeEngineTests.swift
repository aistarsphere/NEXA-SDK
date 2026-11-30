import Foundation
import XCTest

@testable import WakeEngine

/// The shipped wake models (single source: the Android plugin's assets).
let wakeAssets = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()  // WakeEngineTests
    .deletingLastPathComponent()  // Tests
    .deletingLastPathComponent()  // AmeerHelper
    .appendingPathComponent("../../../../packages/star_sphere_assistant/android/src/main/assets/nexa_assistant/wake")
    .standardized

struct Parity: Decodable {
    let n_in: Int
    let n_hidden: Int
    let head_scores: [Double]
    let wav: String
    let stream_scores: [Double]

    static func load() throws -> Parity {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/parity", withExtension: "json"))
        return try JSONDecoder().decode(Parity.self, from: Data(contentsOf: url))
    }
}

/// 16-bit mono PCM WAV -> floats in [-1, 1) (sample / 32768, as the fixture).
func readWav(_ url: URL) throws -> [Float] {
    let d = [UInt8](try Data(contentsOf: url))
    var p = 12
    while p + 8 <= d.count {
        let id = String(bytes: d[p..<p + 4], encoding: .ascii)
        let size = Int(UInt32(d[p + 4]) | UInt32(d[p + 5]) << 8 | UInt32(d[p + 6]) << 16 | UInt32(d[p + 7]) << 24)
        if id == "data" {
            return stride(from: p + 8, to: min(p + 8 + size, d.count) - 1, by: 2).map {
                Float(Int16(bitPattern: UInt16(d[$0]) | UInt16(d[$0 + 1]) << 8)) / 32768
            }
        }
        p += 8 + size + (size & 1)
    }
    throw NSError(domain: "wav", code: 1)
}

final class WakeHeadTests: XCTestCase {
    func testRejectsWrongMagicAndTruncatedFiles() {
        XCTAssertThrowsError(try WakeHead.parse(Data("NOPE\u{1}aaaaaaaaaaaa".utf8))) {
            XCTAssertEqual($0 as? WakeHead.ParseError, .notAWakeHead)
        }
        var bytes: [UInt8] = Array("AMRW".utf8) + [2] + [UInt8](repeating: 0, count: 16)
        XCTAssertThrowsError(try WakeHead.parse(Data(bytes)))  // version 2
        bytes = Array("AMRW".utf8) + [1, 4, 0, 0, 0, 2, 0, 0, 0] + [UInt8](repeating: 0, count: 8)
        XCTAssertThrowsError(try WakeHead.parse(Data(bytes))) {
            XCTAssertEqual($0 as? WakeHead.ParseError, .truncated)
        }
    }

    func testParsesShippedAmirHead() throws {
        let head = try WakeHead.parse(Data(contentsOf: wakeAssets.appendingPathComponent("amir.bin")))
        let fx = try Parity.load()
        XCTAssertEqual(head.nIn, WakeHead.window * WakeHead.embedding)
        XCTAssertEqual(head.nIn, fx.n_in)
        XCTAssertEqual(head.nHidden, fx.n_hidden)
    }

    /// Same inputs as tools/wake_training/swift_parity_fixture.py; the
    /// expected scores come from an independent numpy float64 forward pass.
    func testScoreMatchesPythonReference() throws {
        let head = try WakeHead.parse(Data(contentsOf: wakeAssets.appendingPathComponent("amir.bin")))
        let fx = try Parity.load()
        for (k, expected) in fx.head_scores.enumerated() {
            let x: [Float] = (0..<head.nIn).map { i in
                let t = Float((i * 7919 + k * 104_729) % 2001 - 1000) / Float(2000)
                return head.mu[i] + head.sd[i] * (t * Float(k + 1))
            }
            XCTAssertEqual(Double(head.score(x)), expected, accuracy: 1e-4, "input \(k)")
        }
    }
}

/// Fake features: mel returns 8 frames per call; embed returns the next
/// scripted value in all 96 slots. The head below scores only the newest
/// embedding: sigmoid(mean of it).
final class ScriptedFeatures: WakeFeatures {
    var melInputs: [Int] = []
    var script: [Float]
    var embedCalls = 0
    init(script: [Float]) { self.script = script }
    func mel(_ samples: [Float]) throws -> [[Float]] {
        melInputs.append(samples.count)
        return Array(repeating: [Float](repeating: 0, count: 32), count: 8)
    }
    func embed(_ frames: [[Float]]) throws -> [Float] {
        precondition(frames.count == 76)
        let v = embedCalls < script.count ? script[embedCalls] : -10
        embedCalls += 1
        return [Float](repeating: v, count: 96)
    }
}

func lastEmbeddingHead() -> WakeHead {
    let n = WakeHead.window * WakeHead.embedding
    var w1 = [Float](repeating: 0, count: n)
    for i in (n - WakeHead.embedding)..<n { w1[i] = 1 / Float(WakeHead.embedding) }
    return WakeHead(mu: .init(repeating: 0, count: n), sd: .init(repeating: 1, count: n),
                    w1: w1, b1: [0], w2: [1], b2: 0)
}

final class DetectorChunkingTests: XCTestCase {
    func testFirstChunkSkippedAndContextPrepended() throws {
        let f = ScriptedFeatures(script: [])
        let d = EmbeddingWakeDetector(features: f, head: lastEmbeddingHead(), onWake: { _ in })
        try d.accept([Float](repeating: 0, count: 1280))
        XCTAssertEqual(f.melInputs, [])  // first chunk: context only
        try d.accept([Float](repeating: 0, count: 1279))
        XCTAssertEqual(f.melInputs, [])  // incomplete chunk waits
        try d.accept([0])
        XCTAssertEqual(f.melInputs, [480 + 1280])
    }

    /// 76 mel frames (10 calls of 8) before the first embedding, 16
    /// embeddings before the first score.
    func testWindowsFillBeforeScoring() throws {
        let f = ScriptedFeatures(script: [])
        var scores = 0
        let d = EmbeddingWakeDetector(features: f, head: lastEmbeddingHead(), onWake: { _ in })
        d.onScore = { _ in scores += 1 }
        let chunk = [Float](repeating: 0, count: 1280)
        try d.accept(chunk)  // skipped
        for _ in 0..<9 { try d.accept(chunk) }
        XCTAssertEqual(f.embedCalls, 0)
        try d.accept(chunk)
        XCTAssertEqual(f.embedCalls, 1)
        for _ in 0..<14 { try d.accept(chunk) }
        XCTAssertEqual(scores, 0)
        try d.accept(chunk)
        XCTAssertEqual(f.embedCalls, 16)
        XCTAssertEqual(scores, 1)
    }

    func testOddSizedBuffersMatchWholeChunks() throws {
        func run(_ split: [Int]) throws -> [Int] {
            let f = ScriptedFeatures(script: [])
            let d = EmbeddingWakeDetector(features: f, head: lastEmbeddingHead(), onWake: { _ in })
            var buf = [Float](repeating: 0.25, count: 1280 * 30)
            for k in 0..<buf.count { buf[k] = Float(k % 97) / 97 }
            var i = 0
            var s = 0
            while i < buf.count {
                let n = min(split[s % split.count], buf.count - i)
                try d.accept(Array(buf[i..<i + n]))
                i += n; s += 1
            }
            return [f.melInputs.count, f.embedCalls, d.chunksProcessed]
        }
        XCTAssertEqual(try run([1280]), try run([441, 17, 1999, 160]))
        XCTAssertEqual(try run([1280]), [29, 20, 30])
    }

    /// `hits` consecutive windows at or above the threshold, then a
    /// refractory pause.
    func testHitsAndRefractory() throws {
        // Embedding k is scored at window k-15; first 15 never score.
        let pre = [Float](repeating: -10, count: 15)
        let f = ScriptedFeatures(script: pre + [10, 10, -10, 10, 10, 10, 10, 10, 10])
        var now: TimeInterval = 0
        var wakes: [Float] = []
        let d = EmbeddingWakeDetector(features: f, head: lastEmbeddingHead(), threshold: 0.95, hits: 3,
                                      refractory: 3, clock: { now }, onWake: { wakes.append($0) })
        let chunk = [Float](repeating: 0, count: 1280)
        for _ in 0..<(1 + 10 + 15) { try d.accept(chunk) }  // through window 0
        for _ in 0..<4 { try d.accept(chunk) }  // windows 0-4: 10 10 -10 10 10, no run of 3
        XCTAssertEqual(wakes.count, 0)
        try d.accept(chunk)  // third 10 in a row
        XCTAssertEqual(wakes.count, 1)
        XCTAssertGreaterThan(wakes[0], 0.99)
        now = 1
        for _ in 0..<3 { try d.accept(chunk) }  // another run of 3, inside 3 s
        XCTAssertEqual(wakes.count, 1)
    }
}

/// The real ONNX feature models through ONNX Runtime 1.29 against the
/// Python (onnxruntime) streaming reference on the same synthetic clip.
final class OnnxPipelineParityTests: XCTestCase {
    func testStreamingScoresMatchPythonReference() throws {
        let fx = try Parity.load()
        var wakes = 0
        let (d, phrase) = try WakeModels.detector(directory: wakeAssets) { _ in wakes += 1 }
        XCTAssertEqual(phrase.threshold, 0.95)
        XCTAssertEqual(phrase.hits, 3)
        var scores: [Float] = []
        d.onScore = { scores.append($0) }
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/\(fx.wav)", withExtension: nil))
        let audio = try readWav(url)
        // Microphone-sized buffers (not chunk aligned).
        var i = 0
        while i < audio.count {
            let n = min(4410, audio.count - i)
            try d.accept(Array(audio[i..<i + n]))
            i += n
        }
        XCTAssertEqual(scores.count, fx.stream_scores.count)
        for (k, (s, e)) in zip(scores, fx.stream_scores).enumerated() {
            XCTAssertEqual(Double(s), e, accuracy: 2e-3, "window \(k)")
        }
        XCTAssertEqual(wakes, 1)
    }
}

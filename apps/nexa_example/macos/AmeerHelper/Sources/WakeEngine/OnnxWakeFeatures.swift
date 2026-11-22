import COnnxRuntime
import Foundation

public struct OnnxError: Error, CustomStringConvertible {
    public let description: String
}

/// openWakeWord's two feature extractors (Apache-2.0): a mel spectrogram
/// and Google's speech embedding (96 values per 76 mel frames), run with
/// ONNX Runtime on the CPU, one thread. Port of Android `OnnxWakeFeatures.kt`.
public final class OnnxWakeFeatures: WakeFeatures {
    private let melModel: OpaquePointer
    private let embModel: OpaquePointer
    private var out = [Float](repeating: 0, count: 4096)

    public init(melspectrogram: Data, embedding: Data) throws {
        melModel = try Self.load(melspectrogram)
        do {
            embModel = try Self.load(embedding)
        } catch {
            ort_model_free(melModel)
            throw error
        }
    }

    deinit {
        ort_model_free(melModel)
        ort_model_free(embModel)
    }

    private static func load(_ data: Data) throws -> OpaquePointer {
        var err = [CChar](repeating: 0, count: 512)
        let m = data.withUnsafeBytes { ort_model_load($0.baseAddress, $0.count, &err, err.count) }
        guard let m else { throw OnnxError(description: cString(err)) }
        return m
    }

    private func run(_ model: OpaquePointer, _ input: [Float], _ shape: [Int64]) throws -> ArraySlice<Float> {
        var err = [CChar](repeating: 0, count: 512)
        var count = 0
        let rc = input.withUnsafeBufferPointer { inp in
            shape.withUnsafeBufferPointer { sh in
                out.withUnsafeMutableBufferPointer { o in
                    ort_model_run(model, inp.baseAddress, sh.baseAddress, sh.count, o.baseAddress, o.count,
                                  &count, &err, err.count)
                }
            }
        }
        guard rc == 0 else { throw OnnxError(description: cString(err)) }
        guard count <= out.count else { throw OnnxError(description: "output too large: \(count)") }
        return out[0..<count]
    }

    public func mel(_ samples: [Float]) throws -> [[Float]] {
        let v = try run(melModel, samples, [1, Int64(samples.count)]) // 1 x 1 x frames x 32
        let frames = v.count / 32
        return (0..<frames).map { f in
            (0..<32).map { k in v[v.startIndex + f * 32 + k] / 10 + 2 }
        }
    }

    public func embed(_ frames: [[Float]]) throws -> [Float] {
        var flat = [Float]()
        flat.reserveCapacity(76 * 32)
        for row in frames { flat.append(contentsOf: row) }
        return Array(try run(embModel, flat, [1, 76, 32, 1])) // 1 x 1 x 1 x 96
    }
}

/// One entry of the shared phrase catalog (`phrases.json`).
public struct WakePhrase: Decodable, Sendable {
    public let id: String
    public let label: String
    public let head: String
    public let threshold: Float
    public let hits: Int
    public let status: String?

    public static func load(catalog: Data, id: String) throws -> WakePhrase {
        struct Catalog: Decodable { let phrases: [WakePhrase] }
        let all = try JSONDecoder().decode(Catalog.self, from: catalog).phrases
        guard let p = all.first(where: { $0.id == id }) else {
            throw OnnxError(description: "phrase \(id) not in catalog")
        }
        return p
    }
}

/// Loads the shipped wake models from a directory laid out like the
/// Android assets (`melspectrogram.onnx`, `embedding_model.onnx`,
/// `phrases.json`, `<id>.bin`).
public enum WakeModels {
    public static func detector(
        directory: URL,
        phraseId: String = "amir",
        onWake: @escaping (Float) -> Void
    ) throws -> (EmbeddingWakeDetector, WakePhrase) {
        let phrase = try WakePhrase.load(
            catalog: Data(contentsOf: directory.appendingPathComponent("phrases.json")), id: phraseId)
        let head = try WakeHead.parse(Data(contentsOf: directory.appendingPathComponent(phrase.head)))
        let features = try OnnxWakeFeatures(
            melspectrogram: Data(contentsOf: directory.appendingPathComponent("melspectrogram.onnx")),
            embedding: Data(contentsOf: directory.appendingPathComponent("embedding_model.onnx")))
        let detector = EmbeddingWakeDetector(
            features: features, head: head, threshold: phrase.threshold, hits: phrase.hits,
            refractory: 3, onWake: onWake)
        return (detector, phrase)
    }
}

private func cString(_ buf: [CChar]) -> String {
    let bytes = buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
    return String(decoding: bytes, as: UTF8.self)
}

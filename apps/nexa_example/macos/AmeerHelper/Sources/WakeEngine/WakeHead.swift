import Foundation

/// The small trained classifier on top of the speech-embedding features
/// (port of Android `WakeHead.kt`): the last 16 x 96 embedding values ->
/// probability that the wake phrase just ended. File format (little
/// endian), written by tools/wake_training/train.py:
/// `"AMRW" 0x01, int32 nIn, int32 nHidden, float32 mu[nIn], sd[nIn],
/// W1[nIn*nHidden] (input-major), b1[nHidden], W2[nHidden], b2`.
public struct WakeHead: Sendable {
    public static let embedding = 96
    public static let window = 16

    public enum ParseError: Error, Equatable {
        case notAWakeHead
        case truncated
    }

    let mu: [Float]
    let sd: [Float]
    let w1: [Float]
    let b1: [Float]
    let w2: [Float]
    let b2: Float

    public var nIn: Int { mu.count }
    public var nHidden: Int { b1.count }

    public init(mu: [Float], sd: [Float], w1: [Float], b1: [Float], w2: [Float], b2: Float) {
        self.mu = mu; self.sd = sd; self.w1 = w1; self.b1 = b1; self.w2 = w2; self.b2 = b2
    }

    public static func parse(_ data: Data) throws -> WakeHead {
        let bytes = [UInt8](data)
        guard bytes.count > 13, bytes[0] == 0x41, bytes[1] == 0x4D, bytes[2] == 0x52,
              bytes[3] == 0x57, bytes[4] == 1 else { throw ParseError.notAWakeHead }
        var pos = 5
        func int32() throws -> Int {
            guard pos + 4 <= bytes.count else { throw ParseError.truncated }
            let v = UInt32(bytes[pos]) | UInt32(bytes[pos + 1]) << 8 | UInt32(bytes[pos + 2]) << 16
                | UInt32(bytes[pos + 3]) << 24
            pos += 4
            return Int(Int32(bitPattern: v))
        }
        func floats(_ n: Int) throws -> [Float] {
            guard n >= 0, pos + n * 4 <= bytes.count else { throw ParseError.truncated }
            var out = [Float](repeating: 0, count: n)
            for k in 0..<n {
                let p = pos + k * 4
                let bits = UInt32(bytes[p]) | UInt32(bytes[p + 1]) << 8 | UInt32(bytes[p + 2]) << 16
                    | UInt32(bytes[p + 3]) << 24
                out[k] = Float(bitPattern: bits)
            }
            pos += n * 4
            return out
        }
        let nIn = try int32()
        let nHidden = try int32()
        guard nIn > 0, nHidden > 0 else { throw ParseError.notAWakeHead }
        let mu = try floats(nIn)
        let sd = try floats(nIn)
        let w1 = try floats(nIn * nHidden)
        let b1 = try floats(nHidden)
        let w2 = try floats(nHidden)
        let b2 = try floats(1)[0]
        return WakeHead(mu: mu, sd: sd, w1: w1, b1: b1, w2: w2, b2: b2)
    }

    /// `features` is the flattened window (nIn values). Same arithmetic
    /// order as the Kotlin head (float accumulation, double sigmoid).
    public func score(_ features: [Float]) -> Float {
        precondition(features.count == nIn)
        var h = b1
        w1.withUnsafeBufferPointer { w in
            h.withUnsafeMutableBufferPointer { hp in
                for i in 0..<nIn {
                    let x = (features[i] - mu[i]) / sd[i]
                    if x == 0 { continue }
                    let base = i * nHidden
                    for j in 0..<nHidden { hp[j] += x * w[base + j] }
                }
            }
        }
        var z = b2
        for j in 0..<nHidden where h[j] > 0 { z += h[j] * w2[j] }
        return Float(1.0 / (1.0 + exp(-Double(z))))
    }
}

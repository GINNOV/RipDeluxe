import Foundation

public enum EntropyClassification: String, Codable, Sendable {
    case empty
    case structured
    case planarOrCode
    case pcmOrHigh
    case packedOrRandom

    public var displayName: String {
        switch self {
        case .empty: return "Empty"
        case .structured: return "Structured / Tables"
        case .planarOrCode: return "Planar / Code"
        case .pcmOrHigh: return "Audio / High"
        case .packedOrRandom: return "Packed / Random"
        }
    }
}

public struct EntropyBlock: Codable, Sendable, Equatable {
    public let offset: Int
    public let length: Int
    public let entropy: Double
    public let zeroFraction: Double
    public let classification: EntropyClassification

    public init(offset: Int, length: Int, entropy: Double, zeroFraction: Double, classification: EntropyClassification) {
        self.offset = offset
        self.length = length
        self.entropy = entropy
        self.zeroFraction = zeroFraction
        self.classification = classification
    }
}

public enum EntropyScanner {
    public static func scan(data: Data, blockSize: Int = 512) -> [EntropyBlock] {
        guard !data.isEmpty else { return [] }
        let step = max(64, blockSize)
        var blocks: [EntropyBlock] = []
        blocks.reserveCapacity((data.count + step - 1) / step)

        var counts = [Int](repeating: 0, count: 256)
        let base = data.startIndex
        var offset = 0

        while offset < data.count {
            let len = min(step, data.count - offset)
            for i in 0..<256 { counts[i] = 0 }
            for i in 0..<len {
                counts[Int(data[base + offset + i])] += 1
            }

            let invLen = 1.0 / Double(len)
            var entropy = 0.0
            for c in counts where c > 0 {
                let p = Double(c) * invLen
                entropy -= p * log2(p)
            }
            let zeroFraction = Double(counts[0]) * invLen

            let classification: EntropyClassification
            if entropy < 0.25 || zeroFraction > 0.96 {
                classification = .empty
            } else if entropy < 3.5 {
                classification = .structured
            } else if entropy < 6.2 {
                classification = .planarOrCode
            } else if entropy < 7.4 {
                classification = .pcmOrHigh
            } else {
                classification = .packedOrRandom
            }

            blocks.append(EntropyBlock(
                offset: offset,
                length: len,
                entropy: (entropy * 1000).rounded() / 1000,
                zeroFraction: (zeroFraction * 1000).rounded() / 1000,
                classification: classification
            ))
            offset += step
        }

        return blocks
    }
}

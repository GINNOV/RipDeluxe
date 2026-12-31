import Foundation

public struct RawAudioRegion: Equatable, Sendable {
    public let offset: Int
    public let length: Int
    public let meanAutocorrelation: Double

    public init(offset: Int, length: Int, meanAutocorrelation: Double) {
        self.offset = offset
        self.length = length
        self.meanAutocorrelation = meanAutocorrelation
    }
}

public enum AudioRegionScanner {
    /// Detects contiguous regions of likely headerless 8-bit signed Paula PCM audio
    /// using entropy, DC offset, dynamic range, and lag-1 waveform autocorrelation.
    public static func scan(
        source: BinarySource,
        blockSize: Int = 1024,
        maxGapBytes: Int = 4096,
        minRegionBytes: Int = 4096
    ) -> [RawAudioRegion] {
        let data = source.data
        let total = data.count
        guard total >= blockSize else { return [] }

        let base = data.startIndex
        var counts = [Int](repeating: 0, count: 256)
        var pcmBlocks: [(offset: Int, r1: Double)] = []
        var offset = 0

        while offset + blockSize <= total {
            var sum = 0.0
            for i in 0..<256 { counts[i] = 0 }

            for i in 0..<blockSize {
                let raw = data[base + offset + i]
                counts[Int(raw)] += 1
                sum += Double(Int8(bitPattern: raw))
            }

            let mean = sum / Double(blockSize)
            if abs(mean) > 16.0 {
                offset += blockSize
                continue
            }

            var variance = 0.0
            for i in 0..<blockSize {
                let s = Double(Int8(bitPattern: data[base + offset + i])) - mean
                variance += s * s
            }
            variance /= Double(blockSize)
            let std = sqrt(variance)
            if std < 18.0 {
                offset += blockSize
                continue
            }

            var cov = 0.0
            for i in 0..<(blockSize - 1) {
                let s0 = Double(Int8(bitPattern: data[base + offset + i])) - mean
                let s1 = Double(Int8(bitPattern: data[base + offset + i + 1])) - mean
                cov += s0 * s1
            }
            cov /= Double(blockSize - 1)
            let r1 = cov / variance
            if r1 < 0.55 {
                offset += blockSize
                continue
            }

            let invLen = 1.0 / Double(blockSize)
            var entropy = 0.0
            for c in counts where c > 0 {
                let p = Double(c) * invLen
                entropy -= p * log2(p)
            }

            if entropy >= 4.5 && entropy <= 7.65 {
                pcmBlocks.append((offset: offset, r1: r1))
            }
            offset += blockSize
        }

        // Merge nearby PCM blocks across brief silent gaps
        var merged: [(start: Int, end: Int, r1Sum: Double, count: Int)] = []
        for blk in pcmBlocks {
            if let last = merged.last, blk.offset <= last.end + maxGapBytes {
                merged[merged.count - 1] = (
                    start: last.start,
                    end: blk.offset + blockSize,
                    r1Sum: last.r1Sum + blk.r1,
                    count: last.count + 1
                )
            } else {
                merged.append((start: blk.offset, end: blk.offset + blockSize, r1Sum: blk.r1, count: 1))
            }
        }

        return merged
            .filter { ($0.end - $0.start) >= minRegionBytes }
            .map {
                RawAudioRegion(
                    offset: $0.start,
                    length: $0.end - $0.start,
                    meanAutocorrelation: (($0.r1Sum / Double($0.count)) * 100.0).rounded() / 100.0
                )
            }
    }
}

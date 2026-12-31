import Foundation

public enum PaulaClock: String, CaseIterable, Codable, Identifiable, Sendable {
    case pal
    case ntsc

    public var id: String { rawValue }

    public var frequencyHz: Double {
        switch self {
        case .pal: return 3_546_895.0
        case .ntsc: return 3_579_545.0
        }
    }

    public var displayName: String {
        switch self {
        case .pal: return "PAL"
        case .ntsc: return "NTSC"
        }
    }
}

public struct PaulaAudioParams: Equatable, Codable, Sendable {
    public var offset: Int
    public var length: Int
    public var period: Int
    public var clock: PaulaClock
    public var volume: Int
    public var loopEnabled: Bool
    public var loopStart: Int
    public var loopLength: Int

    public init(
        offset: Int = 0,
        length: Int = 8192,
        period: Int = 358,
        clock: PaulaClock = .pal,
        volume: Int = 64,
        loopEnabled: Bool = false,
        loopStart: Int = 0,
        loopLength: Int = 0
    ) {
        self.offset = max(0, offset)
        self.length = max(0, length)
        self.period = min(max(period, 124), 65535)
        self.clock = clock
        self.volume = min(max(volume, 0), 64)
        self.loopEnabled = loopEnabled
        self.loopStart = max(0, loopStart)
        self.loopLength = max(0, loopLength)
    }

    public var sampleRate: Double {
        PaulaAudio.sampleRate(period: period, clock: clock)
    }
}

public struct WaveformBucket: Sendable, Equatable {
    public let min: Float
    public let max: Float
}

public enum PaulaAudio {
    public static func sampleRate(period: Int, clock: PaulaClock) -> Double {
        let clamped = max(124, min(65535, period))
        return clock.frequencyHz / Double(clamped)
    }

    public static func roundedSampleRate(period: Int, clock: PaulaClock) -> Int {
        Int(sampleRate(period: period, clock: clock).rounded())
    }

    public static func period(forSampleRate hz: Double, clock: PaulaClock) -> Int {
        guard hz > 0 else { return 358 }
        return max(124, min(65535, Int((clock.frequencyHz / hz).rounded())))
    }

    public static func decodeSignedPCMToFloat(_ data: Data, volume64: Int = 64) -> [Float] {
        guard !data.isEmpty else { return [] }
        let gain = Float(min(max(volume64, 0), 64)) / 64.0
        let inv128: Float = gain / 128.0
        var out = [Float](repeating: 0, count: data.count)
        let base = data.startIndex
        for i in 0..<data.count {
            let signed = Int8(bitPattern: data[base + i])
            out[i] = Float(signed) * inv128
        }
        return out
    }

    public static func downsampleWaveform(data: Data, buckets: Int) -> [WaveformBucket] {
        let bucketCount = max(1, buckets)
        guard !data.isEmpty else {
            return Array(repeating: WaveformBucket(min: 0, max: 0), count: bucketCount)
        }

        let base = data.startIndex
        let total = data.count
        var result: [WaveformBucket] = []
        result.reserveCapacity(bucketCount)

        for b in 0..<bucketCount {
            let start = (b * total) / bucketCount
            let end = max(start + 1, ((b + 1) * total) / bucketCount)
            var lo: Float = 1.0
            var hi: Float = -1.0
            for idx in start..<min(end, total) {
                let sample = Float(Int8(bitPattern: data[base + idx])) / 128.0
                if sample < lo { lo = sample }
                if sample > hi { hi = sample }
            }
            if lo > hi { lo = 0; hi = 0 }
            result.append(WaveformBucket(min: lo, max: hi))
        }
        return result
    }
}

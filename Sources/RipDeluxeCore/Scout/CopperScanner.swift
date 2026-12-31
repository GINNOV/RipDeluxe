import Foundation

public struct CopperListHit: Identifiable, Codable, Sendable, Equatable {
    public var id: Int { offset }
    public let offset: Int
    public let length: Int
    public let instructionCount: Int
    public let colorWrites: Int
    public let hasTerminator: Bool
    public let palette: [RGBColor]
}

public enum CopperScanner {
    /// Detects plausible Amiga Copper instruction streams by looking for runs of
    /// MOVE instructions targeting custom chip registers (`$0000...$01FE`) with
    /// multiple `COLOR00..31` (`$0180...$01BE`) writes.
    public static func scan(source: BinarySource, maxHits: Int = 32) -> [CopperListHit] {
        let count = source.count
        guard count >= 24 else { return [] }

        var hits: [CopperListHit] = []
        var offset = 0

        while offset + 24 <= count && hits.count < maxHits {
            guard let firstW1 = source.readUInt16BE(at: offset),
                  isValidColorMove(w1: firstW1) else {
                offset += 2
                continue
            }

            var cursor = offset
            var colorWrites = 0
            var instrCount = 0
            var hasTerminator = false
            var colorMap: [Int: RGBColor] = [:]
            var invalidStreak = 0

            while cursor + 4 <= count && instrCount < 256 {
                guard let w1 = source.readUInt16BE(at: cursor),
                      let w2 = source.readUInt16BE(at: cursor + 2) else { break }

                if w1 == 0xFFFF && w2 == 0xFFFE {
                    hasTerminator = true
                    instrCount += 1
                    cursor += 4
                    break
                }

                if isValidColorMove(w1: w1) && (w2 & 0xF000) == 0 {
                    let regIndex = Int((w1 - 0x0180) / 2)
                    if regIndex >= 0 && regIndex < 32 && colorMap[regIndex] == nil {
                        colorMap[regIndex] = RGBColor(amiga12Bit: w2)
                    }
                    colorWrites += 1
                    instrCount += 1
                    invalidStreak = 0
                    cursor += 4
                } else if isPlausibleCopperMove(w1: w1) || isPlausibleCopperWait(w1: w1, w2: w2) {
                    instrCount += 1
                    invalidStreak = 0
                    cursor += 4
                } else {
                    invalidStreak += 1
                    if invalidStreak >= 1 { break }
                }
            }

            if colorWrites >= 8 || (hasTerminator && colorWrites >= 4 && instrCount >= 5) {
                let maxIdx = colorMap.keys.max() ?? 0
                let targetSize = maxIdx >= 16 ? 32 : max(4, maxIdx + 1)
                var palette = [RGBColor](repeating: RGBColor(r: 0, g: 0, b: 0), count: targetSize)
                for (idx, color) in colorMap where idx < targetSize {
                    palette[idx] = color
                }
                hits.append(CopperListHit(
                    offset: offset,
                    length: cursor - offset,
                    instructionCount: instrCount,
                    colorWrites: colorWrites,
                    hasTerminator: hasTerminator,
                    palette: palette
                ))
                offset = max(offset + 4, cursor)
            } else {
                offset += 2
            }
        }

        return hits
    }

    @inline(__always)
    private static func isValidColorMove(w1: UInt16) -> Bool {
        (w1 & 1) == 0 && w1 >= 0x0180 && w1 <= 0x01BE
    }

    @inline(__always)
    private static func isPlausibleCopperMove(w1: UInt16) -> Bool {
        (w1 & 1) == 0 && w1 <= 0x01FE
    }

    @inline(__always)
    private static func isPlausibleCopperWait(w1: UInt16, w2: UInt16) -> Bool {
        // Copper WAIT has bit 0 of w1 == 1 and bit 0 of w2 == 0 (bit 15 BFD or masked wait)
        (w1 & 1) == 1 && (w2 & 1) == 0 && (w2 & 0x00FE) != 0
    }
}

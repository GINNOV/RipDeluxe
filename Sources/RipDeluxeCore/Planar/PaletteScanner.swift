import Foundation

public enum DetectedPaletteSourceKind: String, Codable, Sendable {
    case rawOCS12Bit = "OCS $0RGB"
    case copperList = "Copper"
    case ilbmCMAP = "ILBM CMAP"
}

public struct DetectedPalette: Identifiable, Codable, Sendable, Equatable {
    public var id: String { "\(sourceKind.rawValue)@\(offset)#\(colorCount)" }
    public let offset: Int
    public let colorCount: Int
    public let colors: [RGBColor]
    public let sourceKind: DetectedPaletteSourceKind
    public let score: Double
    public let label: String

    public init(
        offset: Int,
        colorCount: Int,
        colors: [RGBColor],
        sourceKind: DetectedPaletteSourceKind,
        score: Double,
        label: String
    ) {
        self.offset = offset
        self.colorCount = colorCount
        self.colors = colors
        self.sourceKind = sourceKind
        self.score = score
        self.label = label
    }
}

public enum PaletteScanner {
    public static func scan(
        source: BinarySource,
        nearOffset: Int? = nil,
        limit: Int = 40
    ) -> [DetectedPalette] {
        var found: [DetectedPalette] = []

        // 1. Borrow CMAP palettes from embedded FORM ILBM containers
        let sigHits = SignatureScanner.scan(source: source)
        for hit in sigHits where hit.kind == .iffILBM || hit.kind == .iffPBM {
            if let cmap = extractILBMCMAP(source: source, formOffset: hit.offset) {
                found.append(DetectedPalette(
                    offset: cmap.offset,
                    colorCount: cmap.colors.count,
                    colors: cmap.colors,
                    sourceKind: .ilbmCMAP,
                    score: 100.0 + Double(min(cmap.colors.count, 32)) * 0.5,
                    label: "ILBM CMAP (\(cmap.colors.count) col)"
                ))
            }
        }

        // 2. Copper COLORxx sequences
        let copperHits = CopperScanner.scan(source: source)
        for list in copperHits where list.palette.count >= 4 {
            let uniqueCount = Set(list.palette).count
            let colorCount = list.palette.count >= 17 ? 32 : max(4, list.palette.count)
            let normalized = PlanarDecoder.normalizePalette(list.palette, count: colorCount)
            found.append(DetectedPalette(
                offset: list.offset,
                colorCount: colorCount,
                colors: normalized,
                sourceKind: .copperList,
                score: 80.0 + Double(uniqueCount) * 1.2,
                label: "Copper (\(list.colorWrites) writes)"
            ))
        }

        // 3. Raw 12-bit $0RGB word tables (32-word and 16-word windows, 2-byte aligned)
        found.append(contentsOf: scanRawOCS12BitRuns(source: source))

        // Rank by proximity when nearOffset is supplied, otherwise by score
        let sorted: [DetectedPalette]
        if let target = nearOffset {
            sorted = found.sorted { lhs, rhs in
                let dl = abs(lhs.offset - target)
                let dr = abs(rhs.offset - target)
                let sl = lhs.score - Double(min(dl, 200_000)) / 4000.0
                let sr = rhs.score - Double(min(dr, 200_000)) / 4000.0
                if abs(sl - sr) > 0.001 { return sl > sr }
                return lhs.offset < rhs.offset
            }
        } else {
            sorted = found.sorted { lhs, rhs in
                if abs(lhs.score - rhs.score) > 0.001 { return lhs.score > rhs.score }
                return lhs.offset < rhs.offset
            }
        }

        return Array(sorted.prefix(max(1, limit)))
    }

    public static func extractILBMCMAP(source: BinarySource, formOffset: Int) -> (offset: Int, colors: [RGBColor])? {
        guard source.asciiTag(at: formOffset) == "FORM",
              let formLen = source.readUInt32BE(at: formOffset + 4) else {
            return nil
        }
        let formEnd = min(source.count, formOffset + 8 + Int(formLen))
        var cursor = formOffset + 12
        var guardCount = 0
        while cursor + 8 <= formEnd && guardCount < 128 {
            guardCount += 1
            guard let tag = source.asciiTag(at: cursor),
                  let size = source.readUInt32BE(at: cursor + 4) else { break }
            let payloadStart = cursor + 8
            let payloadLen = Int(size)
            guard payloadStart + payloadLen <= formEnd else { break }
            if tag == "CMAP", payloadLen >= 3 {
                var colors: [RGBColor] = []
                let count = payloadLen / 3
                colors.reserveCapacity(count)
                for i in 0..<count {
                    let p = payloadStart + i * 3
                    if let r = source.readUInt8(at: p),
                       let g = source.readUInt8(at: p + 1),
                       let b = source.readUInt8(at: p + 2) {
                        colors.append(RGBColor(r: r, g: g, b: b))
                    }
                }
                return (payloadStart, colors)
            }
            cursor = payloadStart + payloadLen + (payloadLen & 1)
        }
        return nil
    }

    private static func scanRawOCS12BitRuns(source: BinarySource) -> [DetectedPalette] {
        let count = source.count
        guard count >= 32 else { return [] }

        var results: [DetectedPalette] = []
        var offset = 0
        let maxResults = 80

        while offset + 32 <= count && results.count < maxResults {
            // Try 32-word (64 B) palette first, then 16-word (32 B)
            if let pal32 = evaluateOCSWindow(source: source, offset: offset, wordCount: 32) {
                results.append(pal32)
                offset += 64
                continue
            }
            if let pal16 = evaluateOCSWindow(source: source, offset: offset, wordCount: 16) {
                results.append(pal16)
                offset += 32
                continue
            }
            offset += 2
        }

        return results
    }

    private static func evaluateOCSWindow(source: BinarySource, offset: Int, wordCount: Int) -> DetectedPalette? {
        guard offset + wordCount * 2 <= source.count else { return nil }
        var colors: [RGBColor] = []
        colors.reserveCapacity(wordCount)
        var unique = Set<UInt16>()
        var nonZero = 0
        var hasChromatic = false
        var zeroRun = 0
        var maxZeroRun = 0

        for i in 0..<wordCount {
            guard let word = source.readUInt16BE(at: offset + i * 2) else { return nil }
            // Top nibble MUST be 0x0 for valid 12-bit OCS $0RGB color
            if (word & 0xF000) != 0 { return nil }
            unique.insert(word)
            if word == 0 {
                zeroRun += 1
                if zeroRun > maxZeroRun { maxZeroRun = zeroRun }
            } else {
                zeroRun = 0
                nonZero += 1
                let r = (word >> 8) & 0xF
                let g = (word >> 4) & 0xF
                let b = word & 0xF
                if r != g || g != b { hasChromatic = true }
            }
            colors.append(RGBColor(amiga12Bit: word))
        }

        let minUnique = wordCount == 32 ? 8 : 6
        guard unique.count >= minUnique, nonZero >= wordCount / 2, hasChromatic else { return nil }
        // Avoid long runs of zero words (pointer tables / zero-padded structs)
        if maxZeroRun >= wordCount / 3 { return nil }

        // Avoid strictly increasing/decreasing tables (lookup ramps / offset lists)
        var rawWords: [UInt16] = []
        for i in 0..<wordCount {
            if let w = source.readUInt16BE(at: offset + i * 2) { rawWords.append(w) }
        }
        let transitions = zip(rawWords, rawWords.dropFirst()).filter { $0 != $1 }.count
        guard transitions >= minUnique else { return nil }

        // Score higher for balanced color diversity and rich saturation
        let diversity = Double(unique.count) / Double(wordCount)
        let score = 40.0 + diversity * 30.0 + (wordCount == 32 ? 10.0 : 0.0)
        return DetectedPalette(
            offset: offset,
            colorCount: wordCount,
            colors: colors,
            sourceKind: .rawOCS12Bit,
            score: score,
            label: "OCS $0RGB (\(wordCount) col)"
        )
    }
}

import Foundation

public enum CarvedHitCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case visual
    case audio
    case palette
    case data

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .visual: return "Visual"
        case .audio: return "Audio"
        case .palette: return "Palette"
        case .data: return "Data"
        }
    }
}

public enum CarvedHitKind: Codable, Sendable, Equatable {
    case iffILBM
    case iffPBM
    case iff8SVX
    case iffOther
    case amigaHunk
    case trackerModule
    case rawPaulaAudio
    case packer(String)
    case copperList

    public var category: CarvedHitCategory {
        switch self {
        case .iffILBM, .iffPBM:
            return .visual
        case .iff8SVX, .trackerModule, .rawPaulaAudio:
            return .audio
        case .copperList:
            return .palette
        case .amigaHunk, .packer, .iffOther:
            return .data
        }
    }

    public var displayName: String {
        switch self {
        case .iffILBM: return "FORM ILBM"
        case .iffPBM: return "FORM PBM"
        case .iff8SVX: return "FORM 8SVX"
        case .iffOther: return "FORM IFF"
        case .amigaHunk: return "HUNK"
        case .trackerModule: return "Tracker Module"
        case .rawPaulaAudio: return "Raw Paula Audio"
        case .packer(let name): return "Packer (\(name))"
        case .copperList: return "Copper List"
        }
    }

    public var baseTitle: String {
        switch self {
        case .iffILBM: return "IFF Image"
        case .iffPBM: return "IFF PBM"
        case .iff8SVX: return "8SVX Sample"
        case .iffOther: return "IFF Container"
        case .amigaHunk: return "AmigaDOS HUNK"
        case .trackerModule: return "Tracker Module"
        case .rawPaulaAudio: return "Raw Paula Audio"
        case .packer(let name): return name
        case .copperList: return "Copper Palette"
        }
    }

    public var defaultExtension: String {
        switch self {
        case .iffILBM: return "iff"
        case .iffPBM: return "pbm"
        case .iff8SVX: return "8svx"
        case .iffOther: return "iff"
        case .amigaHunk: return "hunk"
        case .trackerModule: return "mod"
        case .rawPaulaAudio: return "raw"
        case .packer: return "bin"
        case .copperList: return "cop"
        }
    }
}

public struct CarvedHit: Identifiable, Codable, Sendable, Equatable {
    public var id: String { "\(kind.displayName)@\(offset)" }
    public let kind: CarvedHitKind
    public let offset: Int
    public let length: Int?
    public let title: String
    public let detail: String

    public var category: CarvedHitCategory { kind.category }

    public init(kind: CarvedHitKind, offset: Int, length: Int?, title: String, detail: String) {
        self.kind = kind
        self.offset = offset
        self.length = length
        self.title = title
        self.detail = detail
    }
}

public enum SignatureScanner {
    private static let packerMagicTable: [([UInt8], String)] = [
        (Array("PP20".utf8), "PowerPacker 2.0"),
        (Array("CrM!".utf8), "Crunch-Mania"),
        (Array("CrM2".utf8), "Crunch-Mania LZH"),
        (Array("Crm!".utf8), "Crunch-Mania"),
        (Array("Crm2".utf8), "Crunch-Mania LZH"),
        (Array("IMP!".utf8), "File Imploder"),
        (Array("ATN!".utf8), "Imploder (ATN)"),
        (Array("Ice!".utf8), "Pack-Ice"),
        (Array("ICE!".utf8), "Pack-Ice"),
        ([0x52, 0x4E, 0x43, 0x01], "RNC ProPack m1"),
        ([0x52, 0x4E, 0x43, 0x02], "RNC ProPack m2"),
        (Array("S404".utf8), "StoneCracker 4.04"),
        (Array("TPWM".utf8), "TurboPacker"),
        (Array("XPKF".utf8), "XPK Packed")
    ]

    private static let proTrackerTags: Set<String> = ["M.K.", "M!K!", "FLT4", "4CHN", "6CHN", "8CHN"]

    public static func scan(source: BinarySource) -> [CarvedHit] {
        var hits: [CarvedHit] = []
        let data = source.data
        let count = data.count
        let base = data.startIndex

        var i = 0
        while i <= count - 4 {
            let b0 = data[base + i]
            let b1 = data[base + i + 1]
            let b2 = data[base + i + 2]
            let b3 = data[base + i + 3]

            // FORM containers (ILBM, PBM, 8SVX, ANIM, etc.)
            if b0 == 0x46 && b1 == 0x4F && b2 == 0x52 && b3 == 0x4D { // "FORM"
                if let hit = parseFORM(source: source, offset: i) {
                    hits.append(hit)
                }
            }
            // AmigaDOS HUNK_HEADER (0x000003F3)
            else if b0 == 0x00 && b1 == 0x00 && b2 == 0x03 && b3 == 0xF3 {
                if let hit = parseHunkHeader(source: source, offset: i) {
                    hits.append(hit)
                }
            }
            // OctaMED MMD0..MMD3
            else if b0 == 0x4D && b1 == 0x4D && b2 == 0x44 && b3 >= 0x30 && b3 <= 0x33 {
                let tag = String(bytes: [b0, b1, b2, b3], encoding: .ascii) ?? "MMD"
                hits.append(CarvedHit(
                    kind: .trackerModule,
                    offset: i,
                    length: nil,
                    title: "OctaMED \(tag)",
                    detail: "Module header"
                ))
            }
            // ProTracker module signature at +1080
            else if i >= 1080 && (b0 == 0x4D || b0 == 0x46 || b0 == 0x34 || b0 == 0x36 || b0 == 0x38) {
                if let tag = source.asciiTag(at: i), proTrackerTags.contains(tag) {
                    let modStart = i - 1080
                    hits.append(CarvedHit(
                        kind: .trackerModule,
                        offset: modStart,
                        length: nil,
                        title: "ProTracker (\(tag))",
                        detail: "Signature at \(BinarySource.formatHexOffset(i))"
                    ))
                }
            }
            // Known Amiga packer magic headers
            else {
                for (magic, name) in packerMagicTable {
                    if b0 == magic[0] && b1 == magic[1] && b2 == magic[2] && b3 == magic[3] {
                        if magic[0] == 0x52 && magic[1] == 0x4E && magic[2] == 0x43 {
                            guard let unpacked = source.readUInt32BE(at: i + 4),
                                  let packed = source.readUInt32BE(at: i + 8),
                                  unpacked > 0, packed > 0,
                                  unpacked < 16_777_216, packed < UInt32(count) else {
                                break
                            }
                            hits.append(CarvedHit(
                                kind: .packer(name),
                                offset: i,
                                length: Int(packed) + 18,
                                title: name,
                                detail: "\(formatBytes(Int(packed))) → \(formatBytes(Int(unpacked)))"
                            ))
                        } else {
                            hits.append(CarvedHit(
                                kind: .packer(name),
                                offset: i,
                                length: nil,
                                title: name,
                                detail: String(bytes: magic, encoding: .ascii) ?? name
                            ))
                        }
                        break
                    }
                }
            }

            i += 1
        }

        // Plausible Copper COLORxx palettes
        for cop in CopperScanner.scan(source: source) {
            hits.append(CarvedHit(
                kind: .copperList,
                offset: cop.offset,
                length: cop.length,
                title: "Copper Palette",
                detail: "\(cop.colorWrites) colors · \(cop.instructionCount) moves"
            ))
        }

        // Headerless raw Paula 8-bit signed PCM audio regions
        let knownAudioRanges: [Range<Int>] = hits.compactMap { hit in
            guard hit.kind == .iff8SVX || hit.kind == .trackerModule else { return nil }
            let len = hit.length ?? 4096
            return hit.offset..<(hit.offset + len)
        }
        for region in AudioRegionScanner.scan(source: source) {
            let regRange = region.offset..<(region.offset + region.length)
            if knownAudioRanges.contains(where: { $0.overlaps(regRange) }) {
                continue
            }
            hits.append(CarvedHit(
                kind: .rawPaulaAudio,
                offset: region.offset,
                length: region.length,
                title: "Raw Paula Audio",
                detail: "\(formatBytes(region.length)) · 8-bit PCM"
            ))
        }

        let sorted = hits.sorted { $0.offset < $1.offset }
        return assignDistinctTitles(sorted)
    }

    private static func assignDistinctTitles(_ hits: [CarvedHit]) -> [CarvedHit] {
        var totals: [String: Int] = [:]
        for hit in hits {
            totals[hit.kind.displayName, default: 0] += 1
        }
        var seen: [String: Int] = [:]
        return hits.map { hit in
            let key = hit.kind.displayName
            let total = totals[key] ?? 1
            guard total > 1 else { return hit }
            let index = (seen[key] ?? 0) + 1
            seen[key] = index
            return CarvedHit(
                kind: hit.kind,
                offset: hit.offset,
                length: hit.length,
                title: "\(hit.kind.baseTitle) #\(index)",
                detail: hit.detail
            )
        }
    }

    private static func formatBytes(_ bytes: Int) -> String {
        if bytes >= 1024 {
            return String(format: "%.1f KB", Double(bytes) / 1024.0)
        }
        return "\(bytes) B"
    }

    private static func parseFORM(source: BinarySource, offset: Int) -> CarvedHit? {
        guard let bodySize = source.readUInt32BE(at: offset + 4),
              bodySize >= 4,
              let formType = source.asciiTag(at: offset + 8) else {
            return nil
        }

        guard formType.utf8.allSatisfy({ $0 >= 0x20 && $0 <= 0x7E }) else { return nil }
        let totalLength = 8 + Int(bodySize)
        guard totalLength >= 12 && offset + totalLength <= source.count else { return nil }

        switch formType {
        case "ILBM":
            let detail = describeILBM(source: source, formOffset: offset, formEnd: offset + totalLength)
            return CarvedHit(kind: .iffILBM, offset: offset, length: totalLength, title: "IFF Image", detail: detail)
        case "PBM ":
            let detail = describeILBM(source: source, formOffset: offset, formEnd: offset + totalLength)
            return CarvedHit(kind: .iffPBM, offset: offset, length: totalLength, title: "IFF PBM", detail: detail)
        case "8SVX":
            let detail = describe8SVX(source: source, formOffset: offset, formEnd: offset + totalLength)
            return CarvedHit(kind: .iff8SVX, offset: offset, length: totalLength, title: "8SVX Sample", detail: detail)
        case "ANIM", "FTXT", "SMUS", "AIFF":
            return CarvedHit(kind: .iffOther, offset: offset, length: totalLength, title: "IFF \(formType)", detail: formatBytes(totalLength))
        default:
            return nil
        }
    }

    private static func describeILBM(source: BinarySource, formOffset: Int, formEnd: Int) -> String {
        var cursor = formOffset + 12
        var chunks: [String] = []
        var summary = ""
        var steps = 0

        while cursor + 8 <= formEnd && steps < 64 {
            steps += 1
            guard let tag = source.asciiTag(at: cursor),
                  let size = source.readUInt32BE(at: cursor + 4) else { break }
            let payloadStart = cursor + 8
            let payloadLen = Int(size)
            guard payloadStart + payloadLen <= formEnd else { break }
            chunks.append(tag)

            if tag == "BMHD", payloadLen >= 20,
               let w = source.readUInt16BE(at: payloadStart),
               let h = source.readUInt16BE(at: payloadStart + 2),
               let bpl = source.readUInt8(at: payloadStart + 8),
               let masking = source.readUInt8(at: payloadStart + 9),
               let comp = source.readUInt8(at: payloadStart + 10) {
                let compStr = comp == 1 ? "ByteRun1" : "raw"
                let colors = 1 << min(Int(bpl), 8)
                let maskStr = masking == 0 ? "" : " · mask=\(masking)"
                summary = "\(w)×\(h) · \(colors) colors · \(compStr)\(maskStr)"
            }
            cursor = payloadStart + payloadLen + (payloadLen & 1)
        }

        if summary.isEmpty {
            return formatBytes(formEnd - formOffset)
        }
        if chunks.contains("CAMG") {
            return "\(summary) · CAMG"
        }
        return summary
    }

    private static func describe8SVX(source: BinarySource, formOffset: Int, formEnd: Int) -> String {
        var cursor = formOffset + 12
        var steps = 0
        while cursor + 8 <= formEnd && steps < 32 {
            steps += 1
            guard let tag = source.asciiTag(at: cursor),
                  let size = source.readUInt32BE(at: cursor + 4) else { break }
            let payloadStart = cursor + 8
            let payloadLen = Int(size)
            guard payloadStart + payloadLen <= formEnd else { break }
            if tag == "VHDR", payloadLen >= 14,
               let oneShot = source.readUInt32BE(at: payloadStart),
               let repeatLen = source.readUInt32BE(at: payloadStart + 4),
               let rate = source.readUInt16BE(at: payloadStart + 12) {
                let loopStr = repeatLen > 0 ? " · loop" : ""
                return "\(rate) Hz · \(formatBytes(Int(oneShot + repeatLen)))\(loopStr)"
            }
            cursor = payloadStart + payloadLen + (payloadLen & 1)
        }
        return formatBytes(formEnd - formOffset)
    }

    private static func parseHunkHeader(source: BinarySource, offset: Int) -> CarvedHit? {
        guard let strLen = source.readUInt32BE(at: offset + 4), strLen == 0,
              let tableSize = source.readUInt32BE(at: offset + 8),
              let firstHunk = source.readUInt32BE(at: offset + 12),
              let lastHunk = source.readUInt32BE(at: offset + 16),
              tableSize >= 1, tableSize <= 64,
              firstHunk <= lastHunk, lastHunk < tableSize else {
            return nil
        }

        let sizeCount = Int(lastHunk - firstHunk + 1)
        var cursor = offset + 20
        guard cursor + sizeCount * 4 <= source.count else { return nil }

        for _ in 0..<sizeCount {
            guard let raw = source.readUInt32BE(at: cursor) else { return nil }
            let longs = Int(raw & 0x3FFF_FFFF)
            guard longs <= 2_000_000 else { return nil }
            cursor += 4
        }

        var hunksSeen = 0
        var steps = 0
        while cursor + 4 <= source.count && hunksSeen < sizeCount && steps < 256 {
            steps += 1
            guard let rawType = source.readUInt32BE(at: cursor) else { break }
            let hunkType = rawType & 0x3FFF_FFFF
            cursor += 4

            switch hunkType {
            case 0x3E9, 0x3EA, 0x3EC, 0x3F1:
                guard let longs = source.readUInt32BE(at: cursor) else { return nil }
                cursor += 4
                let byteLen = Int(longs) * 4
                if hunkType == 0x3EC {
                    var relocCursor = cursor - 4
                    var relocSteps = 0
                    while relocCursor + 4 <= source.count && relocSteps < 1024 {
                        relocSteps += 1
                        guard let cnt = source.readUInt32BE(at: relocCursor) else { break }
                        relocCursor += 4
                        if cnt == 0 { break }
                        relocCursor += 4 + Int(cnt) * 4
                    }
                    cursor = min(source.count, relocCursor)
                } else {
                    guard cursor + byteLen <= source.count else { return nil }
                    cursor += byteLen
                }
            case 0x3EB:
                guard cursor + 4 <= source.count else { break }
                cursor += 4
            case 0x3F0:
                var symSteps = 0
                while cursor + 4 <= source.count && symSteps < 1024 {
                    symSteps += 1
                    guard let longs = source.readUInt32BE(at: cursor) else { break }
                    cursor += 4
                    if longs == 0 { break }
                    cursor += Int(longs) * 4 + 4
                }
            case 0x3F2:
                hunksSeen += 1
            default:
                steps = 256
            }
        }

        let totalLength = (hunksSeen == sizeCount && cursor > offset) ? (cursor - offset) : nil
        let sizeLabel = totalLength.map { formatBytes($0) } ?? "header valid"
        return CarvedHit(
            kind: .amigaHunk,
            offset: offset,
            length: totalLength,
            title: "AmigaDOS HUNK",
            detail: "\(sizeLabel) · \(sizeCount) hunk(s)"
        )
    }
}

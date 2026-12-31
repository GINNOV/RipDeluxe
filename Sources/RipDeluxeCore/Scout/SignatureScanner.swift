import Foundation

public enum CarvedHitKind: Codable, Sendable, Equatable {
    case iffILBM
    case iffPBM
    case iff8SVX
    case iffOther
    case amigaHunk
    case trackerModule
    case packer(String)
    case copperList

    public var displayName: String {
        switch self {
        case .iffILBM: return "FORM ILBM"
        case .iffPBM: return "FORM PBM"
        case .iff8SVX: return "FORM 8SVX"
        case .iffOther: return "FORM IFF"
        case .amigaHunk: return "HUNK"
        case .trackerModule: return "Tracker Module"
        case .packer(let name): return "Packer (\(name))"
        case .copperList: return "Copper List"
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
                        // Validate RNC payload bounds when possible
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
                                detail: "\(packed) → \(unpacked) B"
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

        // Add plausible Copper lists
        for cop in CopperScanner.scan(source: source) {
            hits.append(CarvedHit(
                kind: .copperList,
                offset: cop.offset,
                length: cop.length,
                title: "Copper List",
                detail: "\(cop.colorWrites) color writes · \(cop.instructionCount) instr"
            ))
        }

        return hits.sorted { $0.offset < $1.offset }
    }

    private static func parseFORM(source: BinarySource, offset: Int) -> CarvedHit? {
        guard let bodySize = source.readUInt32BE(at: offset + 4),
              bodySize >= 4,
              let formType = source.asciiTag(at: offset + 8) else {
            return nil
        }

        // Ensure form type is printable ASCII (filters false positive "FORM" inside English text/code)
        guard formType.utf8.allSatisfy({ $0 >= 0x20 && $0 <= 0x7E }) else { return nil }
        let totalLength = 8 + Int(bodySize)
        guard totalLength >= 12 && offset + totalLength <= source.count else { return nil }

        switch formType {
        case "ILBM":
            let detail = describeILBM(source: source, formOffset: offset, formEnd: offset + totalLength)
            return CarvedHit(kind: .iffILBM, offset: offset, length: totalLength, title: "IFF ILBM", detail: detail)
        case "PBM ":
            let detail = describeILBM(source: source, formOffset: offset, formEnd: offset + totalLength)
            return CarvedHit(kind: .iffPBM, offset: offset, length: totalLength, title: "IFF PBM", detail: detail)
        case "8SVX":
            let detail = describe8SVX(source: source, formOffset: offset, formEnd: offset + totalLength)
            return CarvedHit(kind: .iff8SVX, offset: offset, length: totalLength, title: "IFF 8SVX", detail: detail)
        case "ANIM", "FTXT", "SMUS", "AIFF":
            return CarvedHit(kind: .iffOther, offset: offset, length: totalLength, title: "IFF \(formType)", detail: "\(totalLength) B")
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
                let maskStr = masking == 0 ? "" : " · mask=\(masking)"
                summary = "\(w)×\(h) · \(bpl) bpl · \(compStr)\(maskStr)"
            }
            cursor = payloadStart + payloadLen + (payloadLen & 1)
        }

        if summary.isEmpty {
            return "\(formEnd - formOffset) B"
        }
        let chunkSummary = chunks.joined(separator: ", ")
        return "\(summary) [\(chunkSummary)]"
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
                let loopStr = repeatLen > 0 ? " · loop \(repeatLen) B" : ""
                return "\(rate) Hz · \(oneShot + repeatLen) B\(loopStr)"
            }
            cursor = payloadStart + payloadLen + (payloadLen & 1)
        }
        return "\(formEnd - formOffset) B"
    }

    private static func parseHunkHeader(source: BinarySource, offset: Int) -> CarvedHit? {
        // HUNK_HEADER: 0x000003F3, resident lib names (0-terminated), tableSize, firstHunk, lastHunk, sizes...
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

        var declaredSizes: [Int] = []
        for _ in 0..<sizeCount {
            guard let raw = source.readUInt32BE(at: cursor) else { return nil }
            let longs = Int(raw & 0x3FFF_FFFF)
            guard longs <= 2_000_000 else { return nil }
            declaredSizes.append(longs * 4)
            cursor += 4
        }

        // Walk hunk blocks to find exact end offset
        var hunksSeen = 0
        var steps = 0
        while cursor + 4 <= source.count && hunksSeen < sizeCount && steps < 256 {
            steps += 1
            guard let rawType = source.readUInt32BE(at: cursor) else { break }
            let hunkType = rawType & 0x3FFF_FFFF
            cursor += 4

            switch hunkType {
            case 0x3E9, 0x3EA, 0x3EC, 0x3F1: // CODE, DATA, RELOC32, DEBUG
                guard let longs = source.readUInt32BE(at: cursor) else { return nil }
                cursor += 4
                let byteLen = Int(longs) * 4
                if hunkType == 0x3EC {
                    // RELOC32 is a list of (count, hunkNum, offsets...) terminated by count==0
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
            case 0x3EB: // BSS
                guard cursor + 4 <= source.count else { break }
                cursor += 4
            case 0x3F0: // SYMBOL
                var symSteps = 0
                while cursor + 4 <= source.count && symSteps < 1024 {
                    symSteps += 1
                    guard let longs = source.readUInt32BE(at: cursor) else { break }
                    cursor += 4
                    if longs == 0 { break }
                    cursor += Int(longs) * 4 + 4
                }
            case 0x3F2: // END
                hunksSeen += 1
            default:
                // Unknown hunk type — stop gracefully
                steps = 256
            }
        }

        let totalLength = (hunksSeen == sizeCount && cursor > offset) ? (cursor - offset) : nil
        let sizeLabel = totalLength.map { "\($0) B" } ?? "header valid"
        return CarvedHit(
            kind: .amigaHunk,
            offset: offset,
            length: totalLength,
            title: "AmigaDOS HUNK",
            detail: "\(sizeCount) hunk(s) · \(sizeLabel)"
        )
    }
}

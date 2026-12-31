import Foundation

public enum ADFFilesystem: String, Codable, Sendable, Equatable {
    case ofs = "OFS"
    case ffs = "FFS"
    case ofsIntl = "OFS+INTL"
    case ffsIntl = "FFS+INTL"
    case ofsDC = "OFS+DC"
    case ffsDC = "FFS+DC"
    case ofsLNFS = "OFS+LNFS"
    case ffsLNFS = "FFS+LNFS"
}

public enum ADFClassification: Codable, Sendable, Equatable {
    case dos(filesystem: ADFFilesystem, rootValid: Bool, bootChecksumValid: Bool)
    case ndosTrackloader(bootChecksumValid: Bool)
    case ndosRaw

    public var displayName: String {
        switch self {
        case .dos(let fs, let rootValid, _):
            return rootValid ? "DOS (\(fs.rawValue))" : "DOS? (\(fs.rawValue), invalid root)"
        case .ndosTrackloader(let valid):
            return valid ? "NDOS Trackloader" : "NDOS Trackloader (bad checksum)"
        case .ndosRaw:
            return "NDOS Raw"
        }
    }

    public var isDOS: Bool {
        if case .dos = self { return true }
        return false
    }
}

public struct ADFGeometry: Codable, Sendable, Equatable {
    public let cylinders: Int
    public let heads: Int
    public let sectorsPerTrack: Int
    public let sectorSize: Int

    public var totalTracks: Int { cylinders * heads }
    public var bytesPerTrack: Int { sectorsPerTrack * sectorSize }
    public var totalSectors: Int { totalTracks * sectorsPerTrack }
    public var totalBytes: Int { totalSectors * sectorSize }
    public var rootBlockIndex: Int { totalSectors / 2 }
    public var isHD: Bool { sectorsPerTrack == 22 }

    public static let dd = ADFGeometry(cylinders: 80, heads: 2, sectorsPerTrack: 11, sectorSize: 512)
    public static let hd = ADFGeometry(cylinders: 80, heads: 2, sectorsPerTrack: 22, sectorSize: 512)

    public func track(forOffset offset: Int) -> Int {
        guard offset >= 0, bytesPerTrack > 0 else { return 0 }
        return offset / bytesPerTrack
    }

    public func offset(forTrack track: Int) -> Int {
        max(0, track) * bytesPerTrack
    }

    public func sector(forOffset offset: Int) -> Int {
        guard offset >= 0, sectorSize > 0 else { return 0 }
        return offset / sectorSize
    }
}

public struct ADFInfo: Codable, Sendable, Equatable {
    public let geometry: ADFGeometry
    public let classification: ADFClassification
    public let bootMagic: String
    public let bootChecksumValid: Bool
    public let bootStrings: [String]
}

public enum ADFContainer {
    public static func inspect(data: Data) -> ADFInfo? {
        let geometry: ADFGeometry
        if data.count == ADFGeometry.dd.totalBytes {
            geometry = .dd
        } else if data.count == ADFGeometry.hd.totalBytes {
            geometry = .hd
        } else {
            return nil
        }

        let bootChecksumValid = verifyBootblockChecksum(data: data)
        let bootMagic = asciiPrintable(data: data, offset: 0, length: 4)
        let bootStrings = extractBootStrings(data: data)

        let classification: ADFClassification
        if data.count >= 4,
           data[data.startIndex] == 0x44, // 'D'
           data[data.startIndex + 1] == 0x4F, // 'O'
           data[data.startIndex + 2] == 0x53 // 'S'
        {
            let flags = data[data.startIndex + 3]
            let rootValid = verifyRootBlock(data: data, geometry: geometry)
            if flags <= 7 {
                let fs = filesystem(forFlags: flags)
                if rootValid {
                    classification = .dos(filesystem: fs, rootValid: true, bootChecksumValid: bootChecksumValid)
                } else {
                    // Valid DOS\0 bootblock with no AmigaDOS root block is a classic NDOS trackloader.
                    classification = .ndosTrackloader(bootChecksumValid: bootChecksumValid)
                }
            } else {
                classification = .ndosRaw
            }
        } else {
            let hasBootCode = data.prefix(1024).contains(where: { $0 != 0 })
            classification = hasBootCode ? .ndosTrackloader(bootChecksumValid: bootChecksumValid) : .ndosRaw
        }

        return ADFInfo(
            geometry: geometry,
            classification: classification,
            bootMagic: bootMagic,
            bootChecksumValid: bootChecksumValid,
            bootStrings: bootStrings
        )
    }

    public static func filesystem(forFlags flags: UInt8) -> ADFFilesystem {
        switch flags {
        case 0: return .ofs
        case 1: return .ffs
        case 2: return .ofsIntl
        case 3: return .ffsIntl
        case 4: return .ofsDC
        case 5: return .ffsDC
        case 6: return .ofsLNFS
        default: return .ffsLNFS
        }
    }

    public static func verifyBootblockChecksum(data: Data) -> Bool {
        guard data.count >= 1024 else { return false }
        let base = data.startIndex
        var stored: UInt32 = 0
        for i in 0..<4 {
            stored = (stored << 8) | UInt32(data[base + 4 + i])
        }
        var sum: UInt64 = 0
        var idx = 0
        while idx < 1024 {
            if idx != 4 {
                let word = (UInt32(data[base + idx]) << 24)
                    | (UInt32(data[base + idx + 1]) << 16)
                    | (UInt32(data[base + idx + 2]) << 8)
                    | UInt32(data[base + idx + 3])
                sum += UInt64(word)
                if sum > 0xFFFF_FFFF {
                    sum = (sum & 0xFFFF_FFFF) + (sum >> 32)
                }
            }
            idx += 4
        }
        let calculated = ~UInt32(sum & 0xFFFF_FFFF)
        return calculated == stored
    }

    private static func verifyRootBlock(data: Data, geometry: ADFGeometry) -> Bool {
        let offset = geometry.rootBlockIndex * geometry.sectorSize
        guard offset + geometry.sectorSize <= data.count else { return false }
        let base = data.startIndex + offset
        let primaryType = (UInt32(data[base]) << 24)
            | (UInt32(data[base + 1]) << 16)
            | (UInt32(data[base + 2]) << 8)
            | UInt32(data[base + 3])
        let secOff = base + geometry.sectorSize - 4
        let secondaryType = (UInt32(data[secOff]) << 24)
            | (UInt32(data[secOff + 1]) << 16)
            | (UInt32(data[secOff + 2]) << 8)
            | UInt32(data[secOff + 3])
        return primaryType == 2 && secondaryType == 1
    }

    private static func asciiPrintable(data: Data, offset: Int, length: Int) -> String {
        guard offset >= 0, length >= 0, offset + length <= data.count else { return "" }
        let slice = data[(data.startIndex + offset)..<(data.startIndex + offset + length)]
        return String(slice.map { byte in
            (byte >= 0x20 && byte <= 0x7E) ? Character(UnicodeScalar(byte)) : "."
        })
    }

    private static func extractBootStrings(data: Data) -> [String] {
        guard data.count >= 1024 else { return [] }
        let boot = data.prefix(1024)
        var results: [String] = []
        var current: [UInt8] = []
        for byte in boot {
            if byte >= 0x20 && byte <= 0x7E {
                current.append(byte)
            } else {
                if current.count >= 4 {
                    if let str = String(bytes: current, encoding: .ascii)?
                        .trimmingCharacters(in: .whitespaces), str.count >= 4 {
                        results.append(str)
                    }
                }
                current.removeAll(keepingCapacity: true)
            }
        }
        if current.count >= 4, let str = String(bytes: current, encoding: .ascii)?
            .trimmingCharacters(in: .whitespaces), str.count >= 4 {
            results.append(str)
        }
        return Array(results.prefix(12))
    }
}

import CryptoKit
import Foundation

public enum ContainerKind: Codable, Sendable, Equatable {
    case adf(ADFInfo)
    case kickstartROM
    case rawBinary

    public var displayName: String {
        switch self {
        case .adf(let info):
            let kind = info.geometry.isHD ? "HD 1.76 MB" : "DD 880 KB"
            return "ADF · \(kind) · \(info.classification.displayName)"
        case .kickstartROM:
            return "Kickstart ROM"
        case .rawBinary:
            return "Raw Binary"
        }
    }

    public var shortLabel: String {
        switch self {
        case .adf(let info):
            return info.classification.isDOS ? "ADF DOS" : "ADF NDOS"
        case .kickstartROM:
            return "ROM"
        case .rawBinary:
            return "RAW"
        }
    }
}

public struct BinarySource: Sendable {
    public let data: Data
    public let url: URL?
    public let fileName: String
    public let sha256Hex: String
    public let containerKind: ContainerKind

    public var count: Int { data.count }
    public var isEmpty: Bool { data.isEmpty }

    public var adfInfo: ADFInfo? {
        if case .adf(let info) = containerKind { return info }
        return nil
    }

    public init(data: Data, fileName: String, url: URL? = nil) {
        self.data = data
        self.url = url
        self.fileName = fileName
        let digest = SHA256.hash(data: data)
        self.sha256Hex = digest.map { String(format: "%02x", $0) }.joined()
        self.containerKind = Self.detectContainerKind(data: data, fileName: fileName)
    }

    public static func load(contentsOf url: URL) throws -> BinarySource {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return BinarySource(data: data, fileName: url.lastPathComponent, url: url)
    }

    private static func detectContainerKind(data: Data, fileName: String) -> ContainerKind {
        let ext = (fileName as NSString).pathExtension.lowercased()
        if let adf = ADFContainer.inspect(data: data) {
            return .adf(adf)
        }
        if isLikelyKickstartROM(data: data, ext: ext) {
            return .kickstartROM
        }
        return .rawBinary
    }

    private static func isLikelyKickstartROM(data: Data, ext: String) -> Bool {
        let validSizes: Set<Int> = [262_144, 524_288, 1_048_576]
        guard validSizes.contains(data.count), data.count >= 4 else { return false }
        let base = data.startIndex
        let b0 = data[base]
        let b1 = data[base + 1]
        // Classic Amiga Kickstart begins with 0x1111 or 0x1114 (or 0x1116 on CD32 ext ROM)
        if b0 == 0x11 && (b1 == 0x11 || b1 == 0x14 || b1 == 0x16) {
            return true
        }
        return ext == "rom"
    }

    // MARK: - Bounds-Checked Big-Endian Readers

    @inlinable
    public func readUInt8(at offset: Int) -> UInt8? {
        guard offset >= 0, offset < data.count else { return nil }
        return data[data.startIndex + offset]
    }

    @inlinable
    public func readInt8(at offset: Int) -> Int8? {
        guard let u = readUInt8(at: offset) else { return nil }
        return Int8(bitPattern: u)
    }

    @inlinable
    public func readUInt16BE(at offset: Int) -> UInt16? {
        guard offset >= 0, offset <= data.count - 2 else { return nil }
        let base = data.startIndex + offset
        return (UInt16(data[base]) << 8) | UInt16(data[base + 1])
    }

    @inlinable
    public func readUInt32BE(at offset: Int) -> UInt32? {
        guard offset >= 0, offset <= data.count - 4 else { return nil }
        let base = data.startIndex + offset
        return (UInt32(data[base]) << 24)
            | (UInt32(data[base + 1]) << 16)
            | (UInt32(data[base + 2]) << 8)
            | UInt32(data[base + 3])
    }

    @inlinable
    public func slice(offset: Int, length: Int) -> Data? {
        guard offset >= 0, length >= 0 else { return nil }
        let (end, overflow) = offset.addingReportingOverflow(length)
        guard !overflow, end <= data.count else { return nil }
        return data[(data.startIndex + offset)..<(data.startIndex + end)]
    }

    @inlinable
    public func asciiTag(at offset: Int, length: Int = 4) -> String? {
        guard let slice = slice(offset: offset, length: length) else { return nil }
        return String(bytes: slice, encoding: .ascii)
    }

    public func clampedSlice(offset: Int, length: Int) -> Data {
        guard offset < data.count, length > 0 else { return Data() }
        let start = max(0, offset)
        let end = min(data.count, start + length)
        return data[(data.startIndex + start)..<(data.startIndex + end)]
    }

    public static func formatHexOffset(_ offset: Int) -> String {
        String(format: "0x%06X", max(0, offset))
    }

    public static func parseHexOrDecimal(_ raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        if trimmed.hasPrefix("0x") || trimmed.hasPrefix("0X") {
            return Int(trimmed.dropFirst(2), radix: 16)
        }
        if trimmed.hasPrefix("$") {
            return Int(trimmed.dropFirst(), radix: 16)
        }
        return Int(trimmed, radix: 10)
    }
}

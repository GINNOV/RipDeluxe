import CoreGraphics
import Foundation

public struct RGBColor: Equatable, Hashable, Codable, Sendable {
    public let r: UInt8
    public let g: UInt8
    public let b: UInt8

    public init(r: UInt8, g: UInt8, b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    /// Expands a 12-bit Amiga OCS/ECS `$0RGB` register word (`0x0000...0x0FFF`) to 24-bit RGB.
    public init(amiga12Bit word: UInt16) {
        self.r = UInt8(((word >> 8) & 0x0F) * 17)
        self.g = UInt8(((word >> 4) & 0x0F) * 17)
        self.b = UInt8((word & 0x0F) * 17)
    }

    public func toAmiga12Bit() -> UInt16 {
        let r4 = UInt16(r >> 4) & 0x0F
        let g4 = UInt16(g >> 4) & 0x0F
        let b4 = UInt16(b >> 4) & 0x0F
        return (r4 << 8) | (g4 << 4) | b4
    }

    public var amigaHex: String {
        String(format: "$%03X", toAmiga12Bit())
    }

    public var hexRGB: String {
        String(format: "#%02X%02X%02X", r, g, b)
    }

    public var rgbaUInt32: UInt32 {
        // Little-endian memory layout [R, G, B, A]
        UInt32(r) | (UInt32(g) << 8) | (UInt32(b) << 16) | (0xFF << 24)
    }

    public static func grayscale(count: Int) -> [RGBColor] {
        let n = max(2, count)
        return (0..<n).map { idx in
            let v = UInt8((idx * 255) / (n - 1))
            return RGBColor(r: v, g: v, b: v)
        }
    }

    public static let workbenchPreset: [RGBColor] = [
        RGBColor(amiga12Bit: 0x005A), // Classic WB Blue
        RGBColor(amiga12Bit: 0x0FFF), // White
        RGBColor(amiga12Bit: 0x0002), // Black/Navy
        RGBColor(amiga12Bit: 0x0F80), // Orange
        RGBColor(amiga12Bit: 0x0AAA), // Grey
        RGBColor(amiga12Bit: 0x068B), // Slate Blue
        RGBColor(amiga12Bit: 0x03B5), // Green
        RGBColor(amiga12Bit: 0x0D33), // Red
        RGBColor(amiga12Bit: 0x0FD2), // Yellow
        RGBColor(amiga12Bit: 0x074C), // Purple
        RGBColor(amiga12Bit: 0x03CD), // Cyan
        RGBColor(amiga12Bit: 0x0C6A), // Rose
        RGBColor(amiga12Bit: 0x0555), // Dark Grey
        RGBColor(amiga12Bit: 0x0264), // Dark Green
        RGBColor(amiga12Bit: 0x0842), // Brown
        RGBColor(amiga12Bit: 0x0CCC), // Light Grey
        RGBColor(amiga12Bit: 0x0111),
        RGBColor(amiga12Bit: 0x0E22),
        RGBColor(amiga12Bit: 0x02E2),
        RGBColor(amiga12Bit: 0x0EE2),
        RGBColor(amiga12Bit: 0x022E),
        RGBColor(amiga12Bit: 0x0E2E),
        RGBColor(amiga12Bit: 0x02EE),
        RGBColor(amiga12Bit: 0x0999),
        RGBColor(amiga12Bit: 0x0F66),
        RGBColor(amiga12Bit: 0x06F6),
        RGBColor(amiga12Bit: 0x0FF6),
        RGBColor(amiga12Bit: 0x066F),
        RGBColor(amiga12Bit: 0x0F6F),
        RGBColor(amiga12Bit: 0x06FF),
        RGBColor(amiga12Bit: 0x088F),
        RGBColor(amiga12Bit: 0x0FFE)
    ]
}

public enum PlanarLayout: String, CaseIterable, Codable, Identifiable, Sendable {
    case interleaved
    case sequential
    case bobWithMask
    case hardwareSprite2Bpl
    case attachedSprite4Bpl
    case bitmapFont1Bpl

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .interleaved: return "Interleaved"
        case .sequential: return "Plane-by-Plane"
        case .bobWithMask: return "BOB + Mask"
        case .hardwareSprite2Bpl: return "Sprite (2-bpl)"
        case .attachedSprite4Bpl: return "Attached Sprite (4-bpl)"
        case .bitmapFont1Bpl: return "Font (1-bpl)"
        }
    }

    public var effectiveBitplanesRange: ClosedRange<Int> {
        switch self {
        case .hardwareSprite2Bpl: return 2...2
        case .attachedSprite4Bpl: return 4...4
        case .bitmapFont1Bpl: return 1...1
        case .interleaved, .sequential, .bobWithMask: return 1...6
        }
    }

    public func effectiveBitplanes(requested: Int) -> Int {
        let range = effectiveBitplanesRange
        return min(max(requested, range.lowerBound), range.upperBound)
    }

    public var isFixedSpriteWidth: Bool {
        self == .hardwareSprite2Bpl || self == .attachedSprite4Bpl
    }
}

public enum PaletteSource: Equatable, Codable, Sendable {
    case grayscale
    case workbenchPreset
    case fixed([RGBColor])
    case offset(Int, count: Int)
    case inlinePerRecord(relativeOffset: Int, count: Int)

    public var displayName: String {
        switch self {
        case .grayscale: return "Grayscale"
        case .workbenchPreset: return "Workbench"
        case .fixed: return "Scanned / Borrowed"
        case .offset(let off, let count): return "Offset \(BinarySource.formatHexOffset(off)) (\(count))"
        case .inlinePerRecord(let rel, let count): return "Inline +\(rel) B (\(count))"
        }
    }
}

public struct PlanarParams: Equatable, Codable, Sendable {
    public var offset: Int
    public var width: Int
    public var height: Int
    public var bitplanes: Int
    public var layout: PlanarLayout
    public var modulo: Int
    public var frameCount: Int
    public var gridColumns: Int
    public var recordStride: Int
    public var skipSpriteControlWords: Bool
    public var paletteSource: PaletteSource
    public var showMaskOverlay: Bool

    public init(
        offset: Int = 0,
        width: Int = 320,
        height: Int = 200,
        bitplanes: Int = 5,
        layout: PlanarLayout = .sequential,
        modulo: Int = 0,
        frameCount: Int = 1,
        gridColumns: Int = 1,
        recordStride: Int = 0,
        skipSpriteControlWords: Bool = false,
        paletteSource: PaletteSource = .grayscale,
        showMaskOverlay: Bool = false
    ) {
        self.offset = offset
        self.width = width
        self.height = height
        self.bitplanes = bitplanes
        self.layout = layout
        self.modulo = modulo
        self.frameCount = frameCount
        self.gridColumns = gridColumns
        self.recordStride = recordStride
        self.skipSpriteControlWords = skipSpriteControlWords
        self.paletteSource = paletteSource
        self.showMaskOverlay = showMaskOverlay
    }
}

public struct DecodedPlanarResult: Sendable {
    public let width: Int
    public let height: Int
    public let bitplanes: Int
    public let indexedPixels: [UInt8]
    public let maskPixels: [UInt8]?
    public let rgbaBytes: [UInt8]
    public let palette: [RGBColor]
    public let bytesConsumed: Int
    public let singleFrameBytes: Int
    public let frameCount: Int
    public let gridColumns: Int
    public let cellWidth: Int
    public let cellHeight: Int

    public func makeCGImage() -> CGImage? {
        guard width > 0, height > 0, rgbaBytes.count == width * height * 4 else { return nil }
        let data = Data(rgbaBytes)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue)
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }
}

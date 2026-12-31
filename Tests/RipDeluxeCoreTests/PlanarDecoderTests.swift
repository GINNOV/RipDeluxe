import Foundation
import Testing
@testable import RipDeluxeCore

@Suite("PlanarDecoder")
struct PlanarDecoderTests {
    @Test("Decodes interleaved 2-bitplane bitmap with modulo")
    func interleavedWithModulo() {
        // 16x2, 2 bpl, rowBytes = 2, modulo = 2 (4 bytes per plane-row)
        // Row 0: p0 = 0x8000 (pixel 0 = bit0), p1 = 0x4000 (pixel 1 = bit1)
        // Row 1: p0 = 0xC000, p1 = 0x8000 -> pixel 0 = 3, pixel 1 = 1
        let bytes: [UInt8] = [
            0x80, 0x00, 0xAA, 0xBB, // row 0 p0 + mod
            0x40, 0x00, 0xCC, 0xDD, // row 0 p1 + mod
            0xC0, 0x00, 0xEE, 0xFF, // row 1 p0 + mod
            0x80, 0x00, 0x11, 0x22  // row 1 p1 + mod
        ]
        let source = BinarySource(data: Data(bytes), fileName: "test.bin")
        let result = PlanarDecoder.decode(
            source: source,
            params: PlanarParams(offset: 0, width: 16, height: 2, bitplanes: 2, layout: .interleaved, modulo: 2)
        )
        #expect(result.indexedPixels[0] == 1)
        #expect(result.indexedPixels[1] == 2)
        #expect(result.indexedPixels[2] == 0)
        #expect(result.indexedPixels[16] == 3)
        #expect(result.indexedPixels[17] == 1)
        #expect(result.singleFrameBytes == 16)
    }

    @Test("Decodes sequential tile sheet with inline trailing $0RGB palettes")
    func sequentialWithInlinePalette() {
        // 2 tiles of 16x2, 2 bpl sequential (8 bytes planar) + 4-color $0RGB palette (8 bytes) = 16 B/record
        var bytes: [UInt8] = []
        // Tile 0: pixel (0,0)=color 1, palette[1]=$0F00 (red)
        bytes += [0x80, 0x00, 0x00, 0x00] // plane 0
        bytes += [0x00, 0x00, 0x00, 0x00] // plane 1
        bytes += [0x00, 0x00, 0x0F, 0x00, 0x00, 0xF0, 0x00, 0x0F]
        // Tile 1: pixel (0,0)=color 2, palette[2]=$000F (blue)
        bytes += [0x00, 0x00, 0x00, 0x00]
        bytes += [0x80, 0x00, 0x00, 0x00]
        bytes += [0x00, 0x00, 0x00, 0xF0, 0x00, 0x0F, 0x0F, 0xFF]

        let source = BinarySource(data: Data(bytes), fileName: "tiles.bin")
        let result = PlanarDecoder.decode(
            source: source,
            params: PlanarParams(
                offset: 0,
                width: 16,
                height: 2,
                bitplanes: 2,
                layout: .sequential,
                frameCount: 2,
                gridColumns: 2,
                recordStride: 16,
                paletteSource: .inlinePerRecord(relativeOffset: 8, count: 4)
            )
        )
        #expect(result.width == 32)
        #expect(result.height == 2)
        // Tile 0 pixel (0,0) -> red (255,0,0)
        #expect(result.rgbaBytes[0] == 255)
        #expect(result.rgbaBytes[1] == 0)
        #expect(result.rgbaBytes[2] == 0)
        // Tile 1 pixel (16,0) -> blue (0,0,255)
        let p1 = 16 * 4
        #expect(result.rgbaBytes[p1] == 0)
        #expect(result.rgbaBytes[p1 + 1] == 0)
        #expect(result.rgbaBytes[p1 + 2] == 255)
    }

    @Test("Decodes BOB with mask plane")
    func bobWithMask() {
        // 16x1, 2 bpl + 1 mask plane (2 bytes each = 6 bytes total)
        let bytes: [UInt8] = [
            0x80, 0x00, // p0
            0xC0, 0x00, // p1 -> pixel0=3, pixel1=2
            0x80, 0x00  // mask -> pixel0=1, pixel1=0
        ]
        let source = BinarySource(data: Data(bytes), fileName: "bob.bin")
        let result = PlanarDecoder.decode(
            source: source,
            params: PlanarParams(offset: 0, width: 16, height: 1, bitplanes: 2, layout: .bobWithMask)
        )
        #expect(result.indexedPixels[0] == 3)
        #expect(result.indexedPixels[1] == 2)
        #expect(result.maskPixels?[0] == 1)
        #expect(result.maskPixels?[1] == 0)
    }

    @Test("Decodes 2-bpl hardware sprite with and without control words")
    func hardwareSprite2Bpl() {
        let spriteRow: [UInt8] = [0x80, 0x00, 0x40, 0x00] // pixel0=1, pixel1=2
        let srcNoCtrl = BinarySource(data: Data(spriteRow), fileName: "spr.bin")
        let r1 = PlanarDecoder.decode(
            source: srcNoCtrl,
            params: PlanarParams(offset: 0, width: 16, height: 1, bitplanes: 2, layout: .hardwareSprite2Bpl, skipSpriteControlWords: false)
        )
        #expect(r1.indexedPixels[0] == 1)
        #expect(r1.indexedPixels[1] == 2)

        let withCtrl = Data([0x10, 0x20, 0x11, 0x00] + spriteRow + [0x00, 0x00, 0x00, 0x00])
        let srcCtrl = BinarySource(data: withCtrl, fileName: "spr_ctrl.bin")
        let r2 = PlanarDecoder.decode(
            source: srcCtrl,
            params: PlanarParams(offset: 0, width: 16, height: 1, bitplanes: 2, layout: .hardwareSprite2Bpl, skipSpriteControlWords: true)
        )
        #expect(r2.indexedPixels[0] == 1)
        #expect(r2.indexedPixels[1] == 2)
        #expect(r2.singleFrameBytes == 12)
    }

    @Test("Decodes 4-bpl attached sprite pair")
    func attachedSprite4Bpl() {
        // First sprite (p0=0x8000, p1=0x0000), Second sprite (p2=0x8000, p3=0x8000) -> pixel 0 = 1 | 4 | 8 = 13
        let bytes: [UInt8] = [
            0x80, 0x00, 0x00, 0x00,
            0x80, 0x00, 0x80, 0x00
        ]
        let source = BinarySource(data: Data(bytes), fileName: "att.bin")
        let res = PlanarDecoder.decode(
            source: source,
            params: PlanarParams(offset: 0, width: 16, height: 1, bitplanes: 4, layout: .attachedSprite4Bpl)
        )
        #expect(res.indexedPixels[0] == 13)
        #expect(res.indexedPixels[1] == 0)
    }

    @Test("Decodes 1-bpl 8x7 font sheet")
    func bitmapFont8x7() {
        // Two 8x7 glyphs (7 bytes each = 14 bytes)
        var bytes = [UInt8](repeating: 0, count: 14)
        bytes[0] = 0b10101010 // glyph 0 row 0
        bytes[7] = 0b01010101 // glyph 1 row 0
        let source = BinarySource(data: Data(bytes), fileName: "font.bin")
        let res = PlanarDecoder.decode(
            source: source,
            params: PlanarParams(offset: 0, width: 8, height: 7, bitplanes: 1, layout: .bitmapFont1Bpl, frameCount: 2, gridColumns: 2)
        )
        #expect(res.width == 16)
        #expect(res.height == 7)
        #expect(res.indexedPixels[0] == 1)
        #expect(res.indexedPixels[1] == 0)
        #expect(res.indexedPixels[8] == 0)
        #expect(res.indexedPixels[9] == 1)
    }
}

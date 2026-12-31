import Foundation

public struct PracticeDiskLayout: Equatable, Sendable {
    public let ilbmOffset: Int
    public let ilbmLength: Int
    public let copperOffset: Int
    public let tilesOffset: Int
    public let tileRecordStride: Int
    public let tilePaletteRelOffset: Int
    public let bobOffset: Int
    public let bobRecordStride: Int
    public let bobPaletteOffset: Int
    public let spritesOffset: Int
    public let fontOffset: Int
    public let hunkOffset: Int
    public let sfxOffset: Int
    public let sfxLength: Int
    public let musicOffset: Int
    public let musicLength: Int
    public let totalSize: Int
}

public enum PracticeDiskGenerator {
    public static let fileName = "RipDeluxe_Practice.bin"

    private static let cached: (data: Data, layout: PracticeDiskLayout) = build()

    public static var layout: PracticeDiskLayout { cached.layout }

    public static func makeSource() -> BinarySource {
        BinarySource(data: cached.data, fileName: fileName)
    }

    private static func build() -> (Data, PracticeDiskLayout) {
        var blob = Data()

        func align(_ step: Int) {
            let rem = blob.count % step
            if rem != 0 {
                blob.append(Data(repeating: 0, count: step - rem))
            }
        }

        // Small synthetic header marker
        blob.append(contentsOf: "RIPDEMO1".utf8)
        align(64)

        // 1. Embedded FORM ILBM (64x32, 3-bpl, ByteRun1)
        let ilbmOffset = blob.count
        let ilbmPalette: [RGBColor] = [
            RGBColor(amiga12Bit: 0x0013), // Deep navy
            RGBColor(amiga12Bit: 0x0FFF), // White
            RGBColor(amiga12Bit: 0x0F42), // Boing Red
            RGBColor(amiga12Bit: 0x0FA0), // Amber
            RGBColor(amiga12Bit: 0x02C8), // Emerald
            RGBColor(amiga12Bit: 0x038F), // Cobalt
            RGBColor(amiga12Bit: 0x0C3F), // Magenta
            RGBColor(amiga12Bit: 0x04EF)  // Cyan
        ]
        var ilbmPixels = [UInt8](repeating: 0, count: 64 * 32)
        for y in 0..<32 {
            for x in 0..<64 {
                // Retro checkerboard floor + glowing orb/prism
                let dx = x - 32
                let dy = y - 16
                let d2 = dx * dx + dy * dy
                if d2 <= 121 {
                    let checker = (((x + 4) / 4) + ((y + 4) / 4)).isMultiple(of: 2)
                    ilbmPixels[y * 64 + x] = checker ? 2 : 1
                } else if y > 23 {
                    ilbmPixels[y * 64 + x] = ((x / 8) + (y / 4)).isMultiple(of: 2) ? 5 : 6
                } else if x == 0 || x == 63 || y == 0 || y == 31 {
                    ilbmPixels[y * 64 + x] = 7
                } else if (x % 8 == 0 && y % 8 == 0) {
                    ilbmPixels[y * 64 + x] = 3
                }
            }
        }
        let ilbm = (try? IFFWriter.encodeILBM(
            width: 64,
            height: 32,
            nPlanes: 3,
            palette: ilbmPalette,
            indexedPixels: ilbmPixels,
            compression: .byteRun1
        )) ?? Data()
        blob.append(ilbm)
        let ilbmLength = ilbm.count
        align(64)

        // 2. Copper COLOR00..15 list + terminator
        let copperOffset = blob.count
        let copperColors: [UInt16] = [
            0x0012, 0x0FFF, 0x0F32, 0x0F80, 0x0FE0, 0x02D5, 0x00DF, 0x027F,
            0x093F, 0x0F3A, 0x0C86, 0x0556, 0x0889, 0x0BBC, 0x0357, 0x0134
        ]
        for (idx, word) in copperColors.enumerated() {
            let reg = UInt16(0x0180 + idx * 2)
            blob.append(UInt8((reg >> 8) & 0xFF))
            blob.append(UInt8(reg & 0xFF))
            blob.append(UInt8((word >> 8) & 0xFF))
            blob.append(UInt8(word & 0xFF))
        }
        blob.append(contentsOf: [0xFF, 0xFF, 0xFF, 0xFE])
        align(64)

        // 3. 4 sequential 32x32 4-bpl tiles (512 B) + trailing 16-word $0RGB palette (32 B) = 544 B/record
        let tilesOffset = blob.count
        let tilePalettes: [[UInt16]] = [
            [0x0100, 0x0821, 0x0B42, 0x0E73, 0x0FC8, 0x0410, 0x0621, 0x0931, 0x0222, 0x0555, 0x0888, 0x0BBB, 0x0F40, 0x0FA0, 0x00AF, 0x0FFF],
            [0x0013, 0x0037, 0x006B, 0x009F, 0x07DF, 0x0025, 0x0148, 0x037C, 0x06AE, 0x09EF, 0x0112, 0x0335, 0x0668, 0x099B, 0x0F60, 0x0FFF],
            [0x0020, 0x0051, 0x0182, 0x03C4, 0x08F9, 0x0031, 0x0162, 0x02A3, 0x05E6, 0x0AF3, 0x0044, 0x0276, 0x05A9, 0x08DC, 0x0FD2, 0x0FFF],
            [0x0202, 0x0515, 0x0929, 0x0D4D, 0x0F9F, 0x0305, 0x0618, 0x092B, 0x0C5E, 0x0F8C, 0x0426, 0x0749, 0x0A6C, 0x0D9E, 0x00DF, 0x0FFF]
        ]
        for tileIdx in 0..<4 {
            var pixels = [UInt8](repeating: 0, count: 32 * 32)
            for y in 0..<32 {
                for x in 0..<32 {
                    let v: UInt8
                    switch tileIdx {
                    case 0: // Brickwork
                        let row = y / 8
                        let bx = (x + (row.isMultiple(of: 2) ? 0 : 8)) % 16
                        let by = y % 8
                        v = (by == 0 || bx == 0) ? 5 : ((by == 1 || bx == 1) ? 4 : UInt8(1 + ((x + y) % 3)))
                    case 1: // Beveled diamonds
                        let d = abs((x % 16) - 8) + abs((y % 16) - 8)
                        v = UInt8(min(9, max(0, 9 - d)))
                    case 2: // Circuit grid
                        v = (x == 16 || y == 16) ? 4 : ((abs(x - 16) <= 4 && abs(y - 16) <= 4) ? 14 : UInt8((x ^ y) & 3))
                    default: // Diagonal copper stripes
                        v = UInt8(((x + y) / 4) % 10)
                    }
                    pixels[y * 32 + x] = v
                }
            }
            blob.append(encodeSequentialPlanar(pixels: pixels, width: 32, height: 32, bitplanes: 4))
            for word in tilePalettes[tileIdx] {
                blob.append(UInt8((word >> 8) & 0xFF))
                blob.append(UInt8(word & 0xFF))
            }
        }
        let bobPaletteOffset = tilesOffset + 512
        align(64)

        // 4. 4 BOB+Mask frames (32x16, 4 bpl sequential + 1 mask = 320 B)
        let bobOffset = blob.count
        for f in 0..<4 {
            var pix = [UInt8](repeating: 0, count: 32 * 16)
            var msk = [UInt8](repeating: 0, count: 32 * 16)
            let halfW = 14 - f * 2
            for y in 4..<12 {
                for x in (16 - halfW)..<(16 + halfW) {
                    if x >= 0 && x < 32 {
                        msk[y * 32 + x] = 1
                        if y == 4 || y == 11 {
                            pix[y * 32 + x] = 4
                        } else if x == 16 - halfW || x == 16 + halfW - 1 {
                            pix[y * 32 + x] = 13
                        } else {
                            pix[y * 32 + x] = y < 8 ? 3 : 2
                        }
                    }
                }
            }
            blob.append(encodeSequentialPlanar(pixels: pix, width: 32, height: 16, bitplanes: 4))
            blob.append(encodeSequentialPlanar(pixels: msk, width: 32, height: 16, bitplanes: 1))
        }
        align(64)

        // 5. 8 hardware sprite frames (16x16, 2-bpl interleaved = 64 B each)
        let spritesOffset = blob.count
        for f in 0..<8 {
            let angle = Double(f) * (.pi / 4.0)
            let hiX = 8.0 + cos(angle) * 2.5
            let hiY = 8.0 + sin(angle) * 2.5
            for y in 0..<16 {
                var w0: UInt16 = 0
                var w1: UInt16 = 0
                for x in 0..<16 {
                    let dx = Double(x) - 7.5
                    let dy = Double(y) - 7.5
                    let dist = sqrt(dx * dx + dy * dy)
                    let color: UInt8
                    if dist <= 6.2 {
                        let hd = sqrt((Double(x) - hiX) * (Double(x) - hiX) + (Double(y) - hiY) * (Double(y) - hiY))
                        if hd < 2.2 {
                            color = 1
                        } else if ((x + f) / 3 + y / 3).isMultiple(of: 2) {
                            color = 3
                        } else {
                            color = 2
                        }
                    } else {
                        color = 0
                    }
                    let bit = UInt16(1 << (15 - x))
                    if (color & 1) != 0 { w0 |= bit }
                    if (color & 2) != 0 { w1 |= bit }
                }
                blob.append(UInt8((w0 >> 8) & 0xFF))
                blob.append(UInt8(w0 & 0xFF))
                blob.append(UInt8((w1 >> 8) & 0xFF))
                blob.append(UInt8(w1 & 0xFF))
            }
        }
        align(64)

        // 6. 16 bitmap font glyphs (8x7, 1-bpl, 112 B)
        let fontOffset = blob.count
        let glyphs: [[UInt8]] = [
            [0x3C, 0x66, 0x6E, 0x76, 0x66, 0x66, 0x3C], // 0
            [0x18, 0x38, 0x18, 0x18, 0x18, 0x18, 0x7E], // 1
            [0x3C, 0x66, 0x06, 0x1C, 0x30, 0x66, 0x7E], // 2
            [0x3C, 0x66, 0x06, 0x1C, 0x06, 0x66, 0x3C], // 3
            [0x0C, 0x1C, 0x3C, 0x6C, 0x7E, 0x0C, 0x0C], // 4
            [0x7E, 0x60, 0x7C, 0x06, 0x06, 0x66, 0x3C], // 5
            [0x1C, 0x30, 0x60, 0x7C, 0x66, 0x66, 0x3C], // 6
            [0x7E, 0x66, 0x0C, 0x18, 0x18, 0x18, 0x18], // 7
            [0x3C, 0x66, 0x66, 0x3C, 0x66, 0x66, 0x3C], // 8
            [0x3C, 0x66, 0x66, 0x3E, 0x06, 0x0C, 0x38], // 9
            [0x18, 0x3C, 0x66, 0x66, 0x7E, 0x66, 0x66], // A
            [0x7C, 0x66, 0x66, 0x7C, 0x66, 0x66, 0x7C], // B
            [0x3C, 0x66, 0x60, 0x60, 0x60, 0x66, 0x3C], // C
            [0x78, 0x6C, 0x66, 0x66, 0x66, 0x6C, 0x78], // D
            [0x7E, 0x60, 0x60, 0x7C, 0x60, 0x60, 0x7E], // E
            [0x7E, 0x60, 0x60, 0x7C, 0x60, 0x60, 0x60]  // F
        ]
        for g in glyphs {
            blob.append(contentsOf: g)
        }
        align(64)

        // 7. Embedded AmigaDOS HUNK (0x000003F3)
        let hunkOffset = blob.count
        let hunkWords: [UInt32] = [
            0x0000_03F3, 0, 1, 0, 0, 8,
            0x0000_03EA, 8,
            0x0102_0304, 0x0506_0708, 0x1112_1314, 0x1516_1718,
            0x2122_2324, 0x2526_2728, 0x3132_3334, 0x3536_3738,
            0x0000_03F2
        ]
        for w in hunkWords {
            blob.append(UInt8((w >> 24) & 0xFF))
            blob.append(UInt8((w >> 16) & 0xFF))
            blob.append(UInt8((w >> 8) & 0xFF))
            blob.append(UInt8(w & 0xFF))
        }
        align(256)

        // 8. Raw Paula 8-bit signed PCM SFX (4096 B, period 358 PAL -> 9908 Hz)
        let sfxOffset = blob.count
        let sfxLength = 4096
        let sfxRate = PaulaAudio.sampleRate(period: 358, clock: .pal)
        var sfxPhase = 0.0
        for i in 0..<sfxLength {
            let t = Double(i) / Double(sfxLength)
            let freq = 880.0 * (1.0 - t * 0.72)
            sfxPhase += freq / sfxRate
            let env = (1.0 - t)
            let wave = (sfxPhase - floor(sfxPhase) < 0.5 ? 1.0 : -1.0) * 0.75 * env
            let s = Int8(max(-127, min(127, Int((wave * 110.0).rounded()))))
            blob.append(UInt8(bitPattern: s))
        }
        align(256)

        // 9. Raw Paula looping C-major arpeggio (16384 B, period 500 PAL -> 7094 Hz)
        let musicOffset = blob.count
        let musicLength = 16384
        let musicRate = PaulaAudio.sampleRate(period: 500, clock: .pal)
        let notes: [Double] = [261.63, 329.63, 392.00, 523.25, 392.00, 329.63, 293.66, 392.00]
        var phase = 0.0
        for i in 0..<musicLength {
            let step = (i * notes.count) / musicLength
            let localFrac = Double((i * notes.count) % musicLength) / Double(musicLength)
            let freq = notes[min(step, notes.count - 1)]
            phase += freq / musicRate
            let env = max(0.2, 1.0 - localFrac * 0.7)
            let sq = sin(phase * 2.0 * .pi) >= 0 ? 0.65 : -0.65
            let tri = 2.0 * abs(2.0 * (phase - floor(phase + 0.5))) - 1.0
            let sampleVal = (sq * 0.5 + tri * 0.5) * env * 96.0
            let s = Int8(max(-127, min(127, Int(sampleVal.rounded()))))
            blob.append(UInt8(bitPattern: s))
        }
        align(256)

        let layout = PracticeDiskLayout(
            ilbmOffset: ilbmOffset,
            ilbmLength: ilbmLength,
            copperOffset: copperOffset,
            tilesOffset: tilesOffset,
            tileRecordStride: 544,
            tilePaletteRelOffset: 512,
            bobOffset: bobOffset,
            bobRecordStride: 320,
            bobPaletteOffset: bobPaletteOffset,
            spritesOffset: spritesOffset,
            fontOffset: fontOffset,
            hunkOffset: hunkOffset,
            sfxOffset: sfxOffset,
            sfxLength: sfxLength,
            musicOffset: musicOffset,
            musicLength: musicLength,
            totalSize: blob.count
        )
        return (blob, layout)
    }

    private static func encodeSequentialPlanar(pixels: [UInt8], width: Int, height: Int, bitplanes: Int) -> Data {
        let rowBytes = max(2, ((width + 15) / 16) * 2)
        let planeSize = rowBytes * height
        var out = Data(count: planeSize * bitplanes)
        for p in 0..<bitplanes {
            let bit = UInt8(1 << p)
            let pOff = p * planeSize
            for y in 0..<height {
                for x in 0..<width {
                    if (pixels[y * width + x] & bit) != 0 {
                        out[pOff + y * rowBytes + (x >> 3)] |= UInt8(0x80 >> (x & 7))
                    }
                }
            }
        }
        return out
    }
}

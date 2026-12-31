import Foundation
import Testing
@testable import RipDeluxeCore

@Suite("Scout and Palette Scanner")
struct ScoutAndPaletteTests {
    @Test("Classifies entropy blocks across empty, structured, and high-entropy data")
    func entropyClassification() {
        var data = Data(repeating: 0x00, count: 512)
        data.append(Data((0..<512).map { UInt8($0 & 0x03) }))
        // Deterministic pseudo-random block for high entropy
        var state: UInt64 = 0x1234_5678_9ABC_DEF0
        var high = [UInt8]()
        high.reserveCapacity(512)
        for _ in 0..<512 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            high.append(UInt8((state >> 33) & 0xFF))
        }
        data.append(contentsOf: high)

        let blocks = EntropyScanner.scan(data: data, blockSize: 512)
        #expect(blocks.count == 3)
        #expect(blocks[0].classification == .empty)
        #expect(blocks[1].classification == .structured)
        #expect(blocks[2].classification == .packedOrRandom)
    }

    @Test("Carves embedded FORM ILBM, FORM 8SVX, HUNK, and packer headers")
    func signatureCarving() throws {
        var blob = Data(repeating: 0x00, count: 32)
        let ilbmOffset = blob.count
        let ilbm = try IFFWriter.encodeILBM(
            width: 16, height: 8, nPlanes: 2,
            palette: [RGBColor(r: 0, g: 0, b: 0), RGBColor(r: 255, g: 0, b: 0), RGBColor(r: 0, g: 255, b: 0), RGBColor(r: 0, g: 0, b: 255)],
            indexedPixels: [UInt8](repeating: 1, count: 16 * 8)
        )
        blob.append(ilbm)

        let svxOffset = blob.count
        let svx = IFFWriter.encode8SVX(pcmSigned: Data([0, 10, 20, 0xF6]), sampleRate: 9908, volume64: 64, name: "Ping")
        blob.append(svx)

        let hunkOffset = blob.count
        // Minimal valid AmigaDOS HUNK_HEADER + HUNK_DATA (2 longs) + HUNK_END
        let hunkWords: [UInt32] = [
            0x0000_03F3, 0, 1, 0, 0, 2,
            0x0000_03EA, 2, 0x1122_3344, 0x5566_7788,
            0x0000_03F2
        ]
        for w in hunkWords {
            blob.append(contentsOf: [UInt8((w >> 24) & 0xFF), UInt8((w >> 16) & 0xFF), UInt8((w >> 8) & 0xFF), UInt8(w & 0xFF)])
        }

        let ppOffset = blob.count
        blob.append(contentsOf: "PP20".utf8)
        blob.append(Data(repeating: 0xAA, count: 16))

        let source = BinarySource(data: blob, fileName: "mixed.bin")
        let hits = SignatureScanner.scan(source: source)

        let ilbmHit = hits.first(where: { $0.kind == .iffILBM })
        #expect(ilbmHit?.offset == ilbmOffset)
        #expect(ilbmHit?.length == ilbm.count)

        let svxHit = hits.first(where: { $0.kind == .iff8SVX })
        #expect(svxHit?.offset == svxOffset)
        #expect(svxHit?.length == svx.count)

        let hunkHit = hits.first(where: { $0.kind == .amigaHunk })
        #expect(hunkHit?.offset == hunkOffset)
        #expect(hunkHit?.length == hunkWords.count * 4)

        let ppHit = hits.first(where: { $0.kind == .packer("PowerPacker 2.0") })
        #expect(ppHit?.offset == ppOffset)
    }

    @Test("Detects Copper COLORxx lists and raw OCS $0RGB palettes")
    func copperAndPaletteDetection() {
        var bytes = Data()
        // Copper list writing COLOR00..COLOR07 + terminator
        let copperColors: [UInt16] = [0x0000, 0x0F00, 0x00F0, 0x000F, 0x0FF0, 0x0F0F, 0x00FF, 0x0FFF]
        for (i, c) in copperColors.enumerated() {
            let reg = UInt16(0x0180 + i * 2)
            bytes.append(contentsOf: [UInt8(reg >> 8), UInt8(reg & 0xFF), UInt8(c >> 8), UInt8(c & 0xFF)])
        }
        bytes.append(contentsOf: [0xFF, 0xFF, 0xFF, 0xFE])

        let copperHits = CopperScanner.scan(source: BinarySource(data: bytes, fileName: "cop.bin"))
        #expect(copperHits.count == 1)
        #expect(copperHits[0].hasTerminator == true)
        #expect(copperHits[0].colorWrites == 8)
        #expect(copperHits[0].palette[1] == RGBColor(amiga12Bit: 0x0F00))

        // Raw 16-word OCS palette
        let rawPal: [UInt16] = [
            0x0000, 0x0F11, 0x01F1, 0x011F, 0x0FF1, 0x0F1F, 0x01FF, 0x0EEE,
            0x0842, 0x0369, 0x0963, 0x0693, 0x0396, 0x0936, 0x0639, 0x0C84
        ]
        var palBytes = Data(repeating: 0xFF, count: 8)
        for w in rawPal {
            palBytes.append(contentsOf: [UInt8(w >> 8), UInt8(w & 0xFF)])
        }
        let pals = PaletteScanner.scan(source: BinarySource(data: palBytes, fileName: "pal.bin"))
        #expect(pals.contains(where: { $0.sourceKind == .rawOCS12Bit && $0.offset == 8 && $0.colorCount == 16 }))
    }

    @Test("Detects DD NDOS trackloader ADF and computes track offsets")
    func adfDetection() {
        var adf = Data(repeating: 0x00, count: ADFGeometry.dd.totalBytes)
        // Write DOS\0 magic and non-zero boot code without root block
        adf[0] = 0x44; adf[1] = 0x4F; adf[2] = 0x53; adf[3] = 0x00
        let msg = Array("Custom Loader".utf8)
        for (idx, b) in msg.enumerated() { adf[64 + idx] = b }

        let info = ADFContainer.inspect(data: adf)
        #expect(info != nil)
        #expect(info?.geometry.isHD == false)
        #expect(info?.classification.isDOS == false)
        #expect(info?.geometry.track(forOffset: 0x57800) == 63)
        #expect(info?.bootStrings.contains("Custom Loader") == true)
    }

    @Test("AudioRegionScanner detects raw PCM and ignores zeros/noise")
    func rawAudioDetection() {
        var data = Data(repeating: 0, count: 4096)
        // Smooth 8-bit signed PCM sine wave (8192 bytes)
        let pcmStart = data.count
        for i in 0..<8192 {
            let s = Int8((sin(Double(i) * 0.14) * 90.0).rounded())
            data.append(UInt8(bitPattern: s))
        }
        // High-frequency pseudo-random noise (4096 bytes)
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        for _ in 0..<4096 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            data.append(UInt8((state >> 33) & 0xFF))
        }

        let source = BinarySource(data: data, fileName: "audio_probe.bin")
        let regions = AudioRegionScanner.scan(source: source)
        #expect(regions.count == 1)
        #expect(regions[0].offset == pcmStart)
        #expect(regions[0].length == 8192)

        let hits = SignatureScanner.scan(source: source)
        let rawHit = hits.first(where: { $0.kind == .rawPaulaAudio })
        #expect(rawHit?.category == .audio)
        #expect(CarvedHitKind.iffILBM.category == .visual)
        #expect(CarvedHitKind.copperList.category == .palette)
        #expect(CarvedHitKind.amigaHunk.category == .data)
    }
}

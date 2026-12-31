import Foundation
import Testing
@testable import RipDeluxeCore

@Suite("Exporters and Paula Audio")
struct ExportAndAudioTests {
    @Test("Paula PAL and NTSC period-to-Hz math matches hardware clock")
    func paulaRates() {
        #expect(PaulaAudio.roundedSampleRate(period: 358, clock: .pal) == 9908)
        #expect(PaulaAudio.roundedSampleRate(period: 716, clock: .pal) == 4954)
        #expect(PaulaAudio.roundedSampleRate(period: 250, clock: .pal) == 14188)
        #expect(PaulaAudio.roundedSampleRate(period: 358, clock: .ntsc) == 9999)
    }

    @Test("Encodes valid IFF ILBM (raw & ByteRun1, masking=1, CAMG)")
    func encodeILBM() throws {
        let pixels = (0..<(32 * 8)).map { UInt8($0 & 3) }
        let mask = (0..<(32 * 8)).map { UInt8($0 % 2) }
        let pal = [RGBColor(r: 0, g: 0, b: 0), RGBColor(r: 255, g: 0, b: 0), RGBColor(r: 0, g: 255, b: 0), RGBColor(r: 255, g: 255, b: 255)]

        let raw = try IFFWriter.encodeILBM(
            width: 32, height: 8, nPlanes: 2, palette: pal,
            indexedPixels: pixels, maskPixels: mask, compression: .none, viewMode: 0x0000
        )
        #expect(String(bytes: raw.prefix(4), encoding: .ascii) == "FORM")
        #expect(String(bytes: raw[8..<12], encoding: .ascii) == "ILBM")
        let src = BinarySource(data: raw, fileName: "test.iff")
        #expect(src.readUInt32BE(at: 4) == UInt32(raw.count - 8))
        let hits = SignatureScanner.scan(source: src)
        #expect(hits.first?.kind == .iffILBM)
        #expect(hits.first?.detail.contains("mask=1") == true)
        #expect(hits.first?.detail.contains("CAMG") == true)

        let packed = try IFFWriter.encodeILBM(
            width: 32, height: 8, nPlanes: 2, palette: pal,
            indexedPixels: pixels, compression: .byteRun1
        )
        #expect(SignatureScanner.scan(source: BinarySource(data: packed, fileName: "packed.iff")).first?.detail.contains("ByteRun1") == true)

        // Round-trip decode both raw+mask and ByteRun1 ILBMs via IFFReader
        let decodedRaw = try #require(IFFReader.decodeILBM(data: raw))
        #expect(decodedRaw.width == 32)
        #expect(decodedRaw.height == 8)
        #expect(decodedRaw.bitplanes == 2)
        #expect(decodedRaw.indexedPixels == pixels)
        #expect(decodedRaw.maskPixels == mask)
        #expect(decodedRaw.palette == pal)

        let decodedPacked = try #require(IFFReader.decodeILBM(data: packed))
        #expect(decodedPacked.width == 32)
        #expect(decodedPacked.height == 8)
        #expect(decodedPacked.indexedPixels == pixels)
        #expect(decodedPacked.maskPixels == nil)
    }

    @Test("Encodes valid IFF 8SVX with loop and 8-bit unsigned WAV")
    func encodeAudio() {
        let pcm = Data([0x00, 0x40, 0x7F, 0x80, 0xC0]) // odd length checks pad byte
        let svx = IFFWriter.encode8SVX(
            pcmSigned: pcm, sampleRate: 4954, volume64: 64, name: "Loop", loopEnabled: true, loopStart: 1, loopLength: 4
        )
        let src = BinarySource(data: svx, fileName: "loop.8svx")
        #expect(src.asciiTag(at: 0) == "FORM")
        #expect(src.asciiTag(at: 8) == "8SVX")
        #expect(src.readUInt32BE(at: 4) == UInt32(svx.count - 8))
        #expect(src.readUInt32BE(at: 20) == 1) // oneShot = loopStart
        #expect(src.readUInt32BE(at: 24) == 4) // repeat = loopLength

        let wav = WAVWriter.encodeWAV(pcmSigned: pcm, sampleRate: 4954)
        #expect(String(bytes: wav[0..<4], encoding: .ascii) == "RIFF")
        #expect(String(bytes: wav[8..<12], encoding: .ascii) == "WAVE")
        #expect(wav.count == 44 + pcm.count)
        #expect(wav[44] == 0x80) // signed 0 -> unsigned 128
        #expect(wav[47] == 0x00) // signed -128 -> unsigned 0
    }

    @Test("Round-trips RipRecipe JSON")
    func recipeRoundTrip() throws {
        let recipe = RipRecipe(
            sourceFileName: "demo.bin",
            bookmarks: [
                RipBookmark(name: "Tiles", kind: .planar, planarParams: PlanarParams(offset: 64, width: 32, height: 36, bitplanes: 5, layout: .sequential, frameCount: 12, gridColumns: 12, recordStride: 784, paletteSource: .inlinePerRecord(relativeOffset: 720, count: 32))),
                RipBookmark(name: "Music", kind: .audio, audioParams: PaulaAudioParams(offset: 50000, length: 42742, period: 716, clock: .pal, volume: 64, loopEnabled: true))
            ]
        )
        let json = try recipe.encodeJSON()
        let decoded = try RipRecipe.decodeJSON(json)
        #expect(decoded == recipe)
    }
}

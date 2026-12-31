import Foundation
import Testing
@testable import RipDeluxeCore

@Suite("Guides and Practice Disk")
struct GuideAndPracticeTests {
    @Test("PracticeDiskGenerator produces valid signatures and palettes")
    func practiceDiskSignatures() {
        let source = PracticeDiskGenerator.makeSource()
        let layout = PracticeDiskGenerator.layout
        #expect(source.count == layout.totalSize)
        #expect(source.fileName == PracticeDiskGenerator.fileName)

        let hits = SignatureScanner.scan(source: source)
        #expect(hits.contains(where: { $0.kind == .iffILBM && $0.offset == layout.ilbmOffset }))
        #expect(hits.contains(where: { $0.kind == .copperList && $0.offset == layout.copperOffset }))
        #expect(hits.contains(where: { $0.kind == .amigaHunk && $0.offset == layout.hunkOffset }))

        let palettes = PaletteScanner.scan(source: source)
        #expect(!palettes.isEmpty)
    }

    @Test("Every Quickstart action decodes non-empty pixels or audio")
    func quickstartActionsDecode() {
        let source = PracticeDiskGenerator.makeSource()
        let track = RipGuideCatalog.track(for: .quickstart)
        #expect(track.steps.count == 6)

        for step in track.steps {
            switch step.action {
            case .applyPlanar(let params, _, _):
                let decoded = PlanarDecoder.decode(source: source, params: params)
                #expect(decoded.indexedPixels.contains(where: { $0 != 0 }))
                let cg = decoded.makeCGImage()
                #expect(cg != nil)
                if let cg {
                    let png = HeadlessRenderer.pngData(from: cg)
                    #expect((png?.count ?? 0) > 100)
                }
            case .applyAudio(let params):
                let pcm = source.clampedSlice(offset: params.offset, length: params.length)
                #expect(pcm.count == params.length)
                #expect(pcm.contains(where: { $0 != 0 }))
            case .jumpHex(let off), .jumpVisualOffset(let off):
                #expect(off >= 0 && off < source.count)
            case .none:
                break
            }
        }
    }

    @Test("All guide tracks have unique IDs and valid Amegas ADF offsets")
    func catalogIntegrity() {
        let tracks = RipGuideCatalog.tracks
        #expect(tracks.count == 3)

        var seen = Set<String>()
        for track in tracks {
            for step in track.steps {
                #expect(seen.insert(step.id).inserted)
            }
        }

        let amegas = RipGuideCatalog.track(for: .amegas)
        #expect(amegas.steps.count == 8)
        for step in amegas.steps {
            switch step.action {
            case .applyPlanar(let params, _, _):
                let end = params.offset + max(params.recordStride, 1)
                #expect(params.offset >= 0 && end <= ADFGeometry.dd.totalBytes)
            case .applyAudio(let params):
                #expect(params.offset >= 0 && params.offset + params.length <= ADFGeometry.dd.totalBytes)
            case .jumpHex(let off), .jumpVisualOffset(let off):
                #expect(off >= 0 && off < ADFGeometry.dd.totalBytes)
            case .none:
                break
            }
        }
    }
}

import AppKit
import CoreGraphics
import Foundation
import Observation
import RipDeluxeCore

enum WorkspaceMode: String, CaseIterable, Identifiable {
    case visual = "Visual"
    case audio = "Audio"
    case hex = "Hex"

    var id: String { rawValue }
}

@MainActor
@Observable
final class RipDeluxeState {
    var source: BinarySource?
    var mode: WorkspaceMode = .visual
    var isScanning = false

    // Planar parameters
    var planarParams = PlanarParams(
        offset: 0,
        width: 320,
        height: 200,
        bitplanes: 5,
        layout: .sequential,
        modulo: 0,
        frameCount: 1,
        gridColumns: 1,
        recordStride: 0,
        skipSpriteControlWords: false,
        paletteSource: .workbenchPreset,
        showMaskOverlay: false
    )
    var renderedImage: CGImage?
    var decodedResult: DecodedPlanarResult?
    var canvasZoom: Int = 2
    var fitCanvasToViewport = true
    var renderRevision: UInt64 = 0
    var activeILBMPreviewOffset: Int? = nil
    var showTileGrid = false
    var showHexPeek = true

    // Audio parameters
    var audioParams = PaulaAudioParams(offset: 0, length: 8192, period: 358, clock: .pal, volume: 64, loopEnabled: false)
    var waveformBuckets: [WaveformBucket] = []
    let audioPlayer = PaulaAudioPlayer()

    // Scout data
    var entropyBlocks: [EntropyBlock] = []
    var carvedHits: [CarvedHit] = []
    var detectedPalettes: [DetectedPalette] = []
    var bookmarks: [RipBookmark] = []
    var selectedPaletteID: String?
    var selectedHitCategory: CarvedHitCategory? = nil
    var hitFilter: String = ""
    var statusMessage: String?
    var recentURLs: [URL] = []

    // Sheets
    var showSettings = false

    // Guides
    var showGuides = true
    var selectedGuideTrack: RipGuideTrackID = .quickstart
    var selectedGuideStepID: String = RipGuideCatalog.defaultStepID(for: .quickstart)
    var completedGuideStepIDs: Set<String> = []

    var isPracticeDiskLoaded: Bool {
        source?.fileName == PracticeDiskGenerator.fileName
    }

    var isAmegasADFLoaded: Bool {
        guard let source else { return false }
        return RipGuideCatalog.looksLikeAmegasADF(source)
    }

    @ObservationIgnored private var renderTask: Task<Void, Never>?
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    private static let recentsKey = "RipDeluxeRecentFiles"
    private static let completedGuidesKey = "RipDeluxeCompletedGuideSteps"

    init() {
        loadRecents()
        if let saved = UserDefaults.standard.stringArray(forKey: Self.completedGuidesKey) {
            completedGuideStepIDs = Set(saved)
        }
    }

    // MARK: - File Loading

    func openURL(_ url: URL) {
        if url.pathExtension.lowercased() == "ripdeluxe" || url.lastPathComponent.hasSuffix(".ripdeluxe.json") {
            loadRecipe(from: url)
            return
        }

        do {
            let loaded = try BinarySource.load(contentsOf: url)
            loadBinarySource(loaded)
            recordRecent(url)
            if RipGuideCatalog.looksLikeAmegasADF(loaded) {
                selectGuideTrack(.amegas)
            }
            showToast("Loaded \(loaded.fileName)")
        } catch {
            showToast("Failed to open: \(error.localizedDescription)")
        }
    }

    func loadPracticeDisk() {
        let practice = PracticeDiskGenerator.makeSource()
        loadBinarySource(practice)
        selectGuideTrack(.quickstart)
        showGuides = true
        showToast("Loaded Practice Disk")
    }

    private func loadBinarySource(_ loaded: BinarySource) {
        renderTask?.cancel()
        audioPlayer.stop()
        source = loaded
        mode = .visual
        planarParams = PlanarParams(
            offset: 0,
            width: 320,
            height: 200,
            bitplanes: 5,
            layout: .sequential,
            modulo: 0,
            frameCount: 1,
            gridColumns: 1,
            recordStride: 0,
            skipSpriteControlWords: false,
            paletteSource: .workbenchPreset,
            showMaskOverlay: false
        )
        canvasZoom = 2
        fitCanvasToViewport = true
        showTileGrid = false
        activeILBMPreviewOffset = nil
        renderedImage = nil
        decodedResult = nil
        renderRevision &+= 1
        audioParams.offset = 0
        audioParams.length = min(8192, loaded.count)
        bookmarks = []
        entropyBlocks = []
        carvedHits = []
        detectedPalettes = []
        selectedPaletteID = nil
        scheduleScan()
        schedulePlanarRender()
        refreshWaveform()
    }

    // MARK: - Guides

    func selectGuideTrack(_ trackID: RipGuideTrackID) {
        selectedGuideTrack = trackID
        selectedGuideStepID = RipGuideCatalog.defaultStepID(for: trackID)
    }

    func applyGuideStep(_ step: RipGuideStep) {
        if selectedGuideTrack == .quickstart && !isPracticeDiskLoaded {
            let practice = PracticeDiskGenerator.makeSource()
            loadBinarySource(practice)
        }
        guard source != nil, let action = step.action else {
            return
        }
        switch action {
        case .applyPlanar(let params, let zoom, let showGrid):
            mode = .visual
            planarParams = params
            canvasZoom = zoom
            fitCanvasToViewport = true
            showTileGrid = showGrid
            schedulePlanarRender()
            showToast("Applied: \(step.title)")
        case .applyAudio(let params):
            mode = .audio
            audioParams = params
            refreshWaveform()
            showToast("Loaded audio: \(step.title)")
        case .jumpVisualOffset(let offset):
            activeILBMPreviewOffset = nil
            mode = .visual
            planarParams.offset = offset
            schedulePlanarRender()
            showToast("Jumped to \(BinarySource.formatHexOffset(offset))")
        case .jumpHex(let offset):
            mode = .hex
            planarParams.offset = offset
            showToast("Jumped to \(BinarySource.formatHexOffset(offset))")
        }
    }

    func bookmarkGuideStep(_ step: RipGuideStep) {
        let name = step.bookmarkName ?? step.title
        let bm: RipBookmark
        switch step.action {
        case .applyPlanar(let params, _, _):
            bm = RipBookmark(name: name, kind: .planar, planarParams: params)
        case .applyAudio(let params):
            bm = RipBookmark(name: name, kind: .audio, audioParams: params)
        case .jumpHex(let off), .jumpVisualOffset(let off):
            bm = RipBookmark(name: name, kind: .container, containerOffset: off)
        case .none:
            return
        }
        bookmarks.append(bm)
        showToast("Bookmarked \(name)")
    }

    func toggleGuideStepCompleted(_ stepID: String) {
        if completedGuideStepIDs.contains(stepID) {
            completedGuideStepIDs.remove(stepID)
        } else {
            completedGuideStepIDs.insert(stepID)
        }
        UserDefaults.standard.set(Array(completedGuideStepIDs), forKey: Self.completedGuidesKey)
    }

    func openPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.title = "Open Amiga Disk, ROM, or Binary"
        if panel.runModal() == .OK, let url = panel.url {
            openURL(url)
        }
    }

    private func scheduleScan() {
        scanTask?.cancel()
        guard let currentSource = source else { return }
        isScanning = true
        let blockSize = max(512, min(4096, currentSource.count / 1024))
        scanTask = Task.detached(priority: .userInitiated) {
            let entropy = EntropyScanner.scan(data: currentSource.data, blockSize: blockSize)
            let hits = SignatureScanner.scan(source: currentSource)
            let palettes = PaletteScanner.scan(source: currentSource, limit: 60)
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.source?.sha256Hex == currentSource.sha256Hex else { return }
                self.entropyBlocks = entropy
                self.carvedHits = hits
                self.detectedPalettes = palettes
                self.isScanning = false
            }
        }
    }

    // MARK: - Planar Decoding

    func schedulePlanarRender() {
        renderTask?.cancel()
        activeILBMPreviewOffset = nil
        guard let currentSource = source else {
            renderedImage = nil
            decodedResult = nil
            renderRevision &+= 1
            return
        }
        let params = planarParams
        renderTask = Task.detached(priority: .userInitiated) {
            let decoded = PlanarDecoder.decode(source: currentSource, params: params)
            let cg = decoded.makeCGImage()
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.decodedResult = decoded
                self.renderedImage = cg
                self.renderRevision &+= 1
            }
        }
    }

    // MARK: - Zoom & Viewport

    func zoomIn() {
        fitCanvasToViewport = false
        canvasZoom = min(16, canvasZoom + 1)
    }

    func zoomOut() {
        fitCanvasToViewport = false
        canvasZoom = max(1, canvasZoom - 1)
    }

    func setActualSize() {
        fitCanvasToViewport = false
        canvasZoom = 1
    }

    func toggleFitToViewport() {
        fitCanvasToViewport.toggle()
    }

    func stepByte(_ delta: Int) {
        guard let source else { return }
        if mode == .audio {
            audioParams.offset = min(max(0, audioParams.offset + delta), max(0, source.count - 1))
            refreshWaveform()
        } else {
            planarParams.offset = min(max(0, planarParams.offset + delta), max(0, source.count - 1))
            schedulePlanarRender()
        }
    }

    func stepRow(_ direction: Int) {
        let rBytes = PlanarDecoder.rowBytes(width: planarParams.width, layout: planarParams.layout)
        let rowStep = (rBytes + max(0, planarParams.modulo)) * (planarParams.layout == .interleaved ? planarParams.layout.effectiveBitplanes(requested: planarParams.bitplanes) : 1)
        stepByte(direction * rowStep)
    }

    func stepFrame(_ direction: Int) {
        let auto = PlanarDecoder.singleFrameByteSize(params: planarParams)
        let stride = planarParams.recordStride > 0 ? planarParams.recordStride : auto
        stepByte(direction * stride)
    }

    func adjustWidth(_ delta: Int) {
        guard !planarParams.layout.isFixedSpriteWidth else { return }
        let step = planarParams.layout == .bitmapFont1Bpl ? (delta > 0 ? 8 : -8) : delta
        planarParams.width = min(max(8, planarParams.width + step), 1024)
        schedulePlanarRender()
    }

    func setBitplanes(_ bpl: Int) {
        planarParams.bitplanes = planarParams.layout.effectiveBitplanes(requested: bpl)
        schedulePlanarRender()
    }

    func jumpToOffset(_ offset: Int) {
        guard let source else { return }
        let clamped = min(max(0, offset), max(0, source.count - 1))
        if mode == .audio {
            audioParams.offset = clamped
            refreshWaveform()
        } else {
            planarParams.offset = clamped
            schedulePlanarRender()
        }
    }

    func selectCarvedHit(_ hit: CarvedHit) {
        switch hit.kind {
        case .copperList:
            jumpToOffset(hit.offset)
            if let pal = detectedPalettes.first(where: { $0.offset == hit.offset }) {
                applyDetectedPalette(pal)
            }
        case .iff8SVX:
            if let len = hit.length {
                mode = .audio
                audioParams.offset = hit.offset
                audioParams.length = len
                refreshWaveform()
            } else {
                jumpToOffset(hit.offset)
            }
        case .rawPaulaAudio:
            mode = .audio
            audioParams.offset = hit.offset
            let remaining = max(2, (source?.count ?? 0) - hit.offset)
            audioParams.length = min(hit.length ?? 8192, remaining)
            refreshWaveform()
            showToast("Loaded raw audio — press Space to play")
        case .iffILBM:
            if let len = hit.length,
               let slice = source?.slice(offset: hit.offset, length: len),
               let decoded = IFFReader.decodeILBM(data: slice),
               let cg = decoded.makeCGImage() {
                renderTask?.cancel()
                mode = .visual
                planarParams.offset = hit.offset
                planarParams.width = decoded.width
                planarParams.height = decoded.height
                planarParams.bitplanes = decoded.bitplanes
                planarParams.frameCount = 1
                planarParams.gridColumns = 1
                planarParams.paletteSource = .fixed(decoded.palette)
                activeILBMPreviewOffset = hit.offset
                fitCanvasToViewport = true
                decodedResult = decoded
                renderedImage = cg
                renderRevision &+= 1
                showToast("Previewing IFF ILBM (\(decoded.width)×\(decoded.height))")
                return
            }
            jumpToOffset(hit.offset)
            if let pal = detectedPalettes.first(where: { $0.sourceKind == .ilbmCMAP && abs($0.offset - hit.offset) < 128 }) {
                applyDetectedPalette(pal)
            }
        case .iffPBM:
            jumpToOffset(hit.offset)
            if let pal = detectedPalettes.first(where: { $0.sourceKind == .ilbmCMAP && abs($0.offset - hit.offset) < 128 }) {
                applyDetectedPalette(pal)
            }
        default:
            jumpToOffset(hit.offset)
        }
    }

    func applyDetectedPalette(_ palette: DetectedPalette) {
        selectedPaletteID = palette.id
        if palette.sourceKind == .rawOCS12Bit {
            planarParams.paletteSource = .offset(palette.offset, count: palette.colorCount)
        } else {
            planarParams.paletteSource = .fixed(palette.colors)
        }
        schedulePlanarRender()
        showToast("Applied \(palette.label)")
    }

    func scanPalettesNearCursor() {
        guard let source else { return }
        let target = planarParams.offset
        detectedPalettes = PaletteScanner.scan(source: source, nearOffset: target, limit: 60)
        showToast("Ranked palettes near \(BinarySource.formatHexOffset(target))")
    }

    // MARK: - Audio

    func currentAudioSlice() -> Data {
        guard let source else { return Data() }
        return source.clampedSlice(offset: audioParams.offset, length: audioParams.length)
    }

    func refreshWaveform() {
        let slice = currentAudioSlice()
        waveformBuckets = PaulaAudio.downsampleWaveform(data: slice, buckets: 320)
    }

    func toggleAudioPlayback() {
        if audioPlayer.isPlaying {
            audioPlayer.stop()
        } else {
            audioPlayer.play(pcmSigned: currentAudioSlice(), params: audioParams)
            if let err = audioPlayer.lastError {
                showToast(err)
            }
        }
    }

    // MARK: - Bookmarks & Recipes

    func addBookmark() {
        let name: String
        let bookmark: RipBookmark
        if mode == .audio {
            name = "Audio_\(String(format: "%06X", audioParams.offset))"
            bookmark = RipBookmark(name: name, kind: .audio, audioParams: audioParams)
        } else {
            name = "\(planarParams.layout.rawValue)_\(String(format: "%06X", planarParams.offset))"
            bookmark = RipBookmark(name: name, kind: .planar, planarParams: planarParams)
        }
        bookmarks.append(bookmark)
        showToast("Bookmarked \(name)")
    }

    func restoreBookmark(_ bookmark: RipBookmark) {
        switch bookmark.kind {
        case .planar:
            if let params = bookmark.planarParams {
                mode = .visual
                planarParams = params
                schedulePlanarRender()
            }
        case .audio:
            if let params = bookmark.audioParams {
                mode = .audio
                audioParams = params
                refreshWaveform()
            }
        case .container:
            if let off = bookmark.containerOffset {
                jumpToOffset(off)
            }
        }
    }

    func saveRecipe() {
        guard let source else { return }
        let recipe = RipRecipe(sourceFileName: source.fileName, sourceSHA256: source.sha256Hex, bookmarks: bookmarks)
        guard let data = try? recipe.encodeJSON() else { return }
        let defaultName = "\((source.fileName as NSString).deletingPathExtension).ripdeluxe.json"
        if SuiteHandoff.saveFile(data: data, defaultName: defaultName, allowedExtension: "json") {
            showToast("Saved recipe")
        }
    }

    func loadRecipe(from url: URL) {
        do {
            let data = try Data(contentsOf: url)
            let recipe = try RipRecipe.decodeJSON(data)
            bookmarks = recipe.bookmarks
            showToast("Loaded \(recipe.bookmarks.count) bookmark(s)")
        } catch {
            showToast("Invalid recipe: \(error.localizedDescription)")
        }
    }

    // MARK: - Exports & Suite Handoff

    func buildCurrentILBM() -> Data? {
        guard let decoded = decodedResult else { return nil }
        return try? IFFWriter.encodeILBM(
            width: decoded.width,
            height: decoded.height,
            nPlanes: decoded.bitplanes,
            palette: decoded.palette,
            indexedPixels: decoded.indexedPixels,
            maskPixels: decoded.maskPixels
        )
    }

    func buildCurrent8SVX() -> Data {
        let pcm = currentAudioSlice()
        let rate = PaulaAudio.roundedSampleRate(period: audioParams.period, clock: audioParams.clock)
        let name = "rip_\(String(format: "%06X", audioParams.offset))"
        return IFFWriter.encode8SVX(
            pcmSigned: pcm,
            sampleRate: rate,
            volume64: audioParams.volume,
            name: name,
            loopEnabled: audioParams.loopEnabled,
            loopStart: audioParams.loopStart,
            loopLength: audioParams.loopLength
        )
    }

    func editInPixDeluxe() {
        guard let ilbm = buildCurrentILBM() else {
            showToast("No planar image to export")
            return
        }
        let name = "rip_\(String(format: "%06X", planarParams.offset))"
        switch SuiteHandoff.openInPixDeluxe(ilbmData: ilbm, suggestedName: name) {
        case .success:
            showToast("Opened in PixDeluxe")
        case .failure(let error):
            showToast(error.localizedDescription)
        }
    }

    func openInAuDeluxe() {
        let svx = buildCurrent8SVX()
        let name = "rip_\(String(format: "%06X", audioParams.offset))"
        switch SuiteHandoff.openInAuDeluxe(svxData: svx, suggestedName: name) {
        case .success:
            showToast("Sent .8svx to AuDeluxe")
        case .failure(let error):
            showToast(error.localizedDescription)
        }
    }

    func exportCurrentILBM() {
        guard let ilbm = buildCurrentILBM() else { return }
        _ = SuiteHandoff.saveFile(data: ilbm, defaultName: "rip_\(String(format: "%06X", planarParams.offset)).iff", allowedExtension: "iff")
    }

    func exportCurrentPNG() {
        guard let cg = renderedImage, let png = HeadlessRenderer.pngData(from: cg) else { return }
        _ = SuiteHandoff.saveFile(data: png, defaultName: "rip_\(String(format: "%06X", planarParams.offset)).png", allowedExtension: "png")
    }

    func exportCurrent8SVX() {
        let svx = buildCurrent8SVX()
        _ = SuiteHandoff.saveFile(data: svx, defaultName: "rip_\(String(format: "%06X", audioParams.offset)).8svx", allowedExtension: "8svx")
    }

    func exportCurrentWAV() {
        let pcm = currentAudioSlice()
        let rate = PaulaAudio.roundedSampleRate(period: audioParams.period, clock: audioParams.clock)
        let wav = WAVWriter.encodeWAV(pcmSigned: pcm, sampleRate: rate)
        _ = SuiteHandoff.saveFile(data: wav, defaultName: "rip_\(String(format: "%06X", audioParams.offset)).wav", allowedExtension: "wav")
    }

    func extractCarvedHit(_ hit: CarvedHit) {
        guard let source, let len = hit.length, let slice = source.slice(offset: hit.offset, length: len) else {
            showToast("Hit has no bounded length")
            return
        }
        let name = "\(hit.kind.displayName.lowercased().replacingOccurrences(of: " ", with: "_"))_\(String(format: "%06X", hit.offset)).\(hit.kind.defaultExtension)"
        if SuiteHandoff.saveFile(data: slice, defaultName: name, allowedExtension: hit.kind.defaultExtension) {
            showToast("Extracted \(name)")
        }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        statusMessage = message
        toastTask = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled {
                statusMessage = nil
            }
        }
    }

    // MARK: - Recents

    private func loadRecents() {
        guard let paths = UserDefaults.standard.stringArray(forKey: Self.recentsKey) else { return }
        recentURLs = paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func recordRecent(_ url: URL) {
        var list = recentURLs.filter { $0.path != url.path }
        list.insert(url, at: 0)
        recentURLs = Array(list.prefix(8))
        UserDefaults.standard.set(recentURLs.map(\.path), forKey: Self.recentsKey)
    }
}

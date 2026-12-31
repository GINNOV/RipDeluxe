import Foundation

public enum RipBookmarkKind: String, Codable, Sendable {
    case planar
    case audio
    case container
}

public struct RipBookmark: Identifiable, Codable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    public var kind: RipBookmarkKind
    public var planarParams: PlanarParams?
    public var audioParams: PaulaAudioParams?
    public var containerOffset: Int?
    public var containerLength: Int?
    public var containerExtension: String?

    public init(
        id: UUID = UUID(),
        name: String,
        kind: RipBookmarkKind,
        planarParams: PlanarParams? = nil,
        audioParams: PaulaAudioParams? = nil,
        containerOffset: Int? = nil,
        containerLength: Int? = nil,
        containerExtension: String? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.planarParams = planarParams
        self.audioParams = audioParams
        self.containerOffset = containerOffset
        self.containerLength = containerLength
        self.containerExtension = containerExtension
    }
}

public struct RipRecipe: Codable, Sendable, Equatable {
    public var schemaVersion: Int
    public var sourceFileName: String
    public var sourceSHA256: String?
    public var bookmarks: [RipBookmark]

    public init(
        schemaVersion: Int = 1,
        sourceFileName: String,
        sourceSHA256: String? = nil,
        bookmarks: [RipBookmark]
    ) {
        self.schemaVersion = schemaVersion
        self.sourceFileName = sourceFileName
        self.sourceSHA256 = sourceSHA256
        self.bookmarks = bookmarks
    }

    public func encodeJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    public static func decodeJSON(_ data: Data) throws -> RipRecipe {
        try JSONDecoder().decode(RipRecipe.self, from: data)
    }
}

public struct RecipeExportItem: Codable, Sendable, Equatable {
    public let name: String
    public let kind: String
    public let outputPaths: [String]
}

public enum RipRecipeRunner {
    public static func apply(
        recipe: RipRecipe,
        to source: BinarySource,
        outputDirectory: URL
    ) throws -> [RecipeExportItem] {
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        var results: [RecipeExportItem] = []

        for bookmark in recipe.bookmarks {
            let safeName = sanitizeFileName(bookmark.name)
            var paths: [String] = []

            switch bookmark.kind {
            case .planar:
                guard let params = bookmark.planarParams else { continue }
                let decoded = PlanarDecoder.decode(source: source, params: params)
                let iffData = try IFFWriter.encodeILBM(
                    width: decoded.width,
                    height: decoded.height,
                    nPlanes: decoded.bitplanes,
                    palette: decoded.palette,
                    indexedPixels: decoded.indexedPixels,
                    maskPixels: decoded.maskPixels
                )
                let iffURL = outputDirectory.appendingPathComponent("\(safeName).iff")
                try iffData.write(to: iffURL, options: .atomic)
                paths.append(iffURL.path)

                if let cgImage = decoded.makeCGImage(), let png = HeadlessRenderer.pngData(from: cgImage) {
                    let pngURL = outputDirectory.appendingPathComponent("\(safeName).png")
                    try png.write(to: pngURL, options: .atomic)
                    paths.append(pngURL.path)
                }

            case .audio:
                guard let params = bookmark.audioParams else { continue }
                let pcm = source.clampedSlice(offset: params.offset, length: params.length)
                let rate = PaulaAudio.roundedSampleRate(period: params.period, clock: params.clock)
                let svx = IFFWriter.encode8SVX(
                    pcmSigned: pcm,
                    sampleRate: rate,
                    volume64: params.volume,
                    name: bookmark.name,
                    loopEnabled: params.loopEnabled,
                    loopStart: params.loopStart,
                    loopLength: params.loopLength
                )
                let svxURL = outputDirectory.appendingPathComponent("\(safeName).8svx")
                try svx.write(to: svxURL, options: .atomic)
                paths.append(svxURL.path)

                let wav = WAVWriter.encodeWAV(pcmSigned: pcm, sampleRate: rate)
                let wavURL = outputDirectory.appendingPathComponent("\(safeName).wav")
                try wav.write(to: wavURL, options: .atomic)
                paths.append(wavURL.path)

            case .container:
                guard let offset = bookmark.containerOffset, let len = bookmark.containerLength,
                      let slice = source.slice(offset: offset, length: len) else { continue }
                let ext = bookmark.containerExtension ?? "bin"
                let outURL = outputDirectory.appendingPathComponent("\(safeName).\(ext)")
                try slice.write(to: outURL, options: .atomic)
                paths.append(outURL.path)
            }

            results.append(RecipeExportItem(name: bookmark.name, kind: bookmark.kind.rawValue, outputPaths: paths))
        }

        return results
    }

    public static func sanitizeFileName(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = raw.unicodeScalars
            .map { allowed.contains($0) ? Character($0) : "_" }
        let str = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return str.isEmpty ? "asset" : str
    }
}

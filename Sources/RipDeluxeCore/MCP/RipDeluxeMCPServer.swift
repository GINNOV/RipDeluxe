import Foundation

public final class RipDeluxeMCPServer: Sendable {
    public static let serverName = "rip-deluxe"
    public static let protocolVersion = "2024-11-05"

    public static var serverExecutablePath: String {
        if let bundlePath = Bundle.main.executablePath,
           bundlePath.contains(".app/Contents/MacOS/") {
            return bundlePath
        }
        return "/Applications/RipDeluxe.app/Contents/MacOS/RipDeluxe"
    }

    public static func standardMCPConfigJSON() -> String {
        let escaped = serverExecutablePath
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return """
        {
          "mcpServers": {
            "\(serverName)": {
              "command": "\(escaped)",
              "args": ["--mcp-server"]
            }
          }
        }
        """
    }

    public static func codexCLICommand() -> String {
        "codex mcp add \(serverName) -- \"\(serverExecutablePath)\" --mcp-server"
    }

    public static let toolSummaries: [(name: String, summary: String)] = [
        ("inspect_binary", "Inspect size, SHA-256, ADF geometry (DOS/NDOS), and container type"),
        ("scan_entropy_and_signatures", "Block entropy profile + FORM, HUNK, tracker, Copper & packer scan"),
        ("find_palettes", "Find and rank OCS $0RGB, Copper, and ILBM CMAP palettes"),
        ("render_planar", "Decode raw planar/sprite/BOB/font data, return PNG preview & export IFF/PNG"),
        ("extract_container", "Extract an embedded FORM or HUNK byte range safely"),
        ("export_audio", "Slice raw Paula 8-bit signed PCM and export .8svx / .wav"),
        ("apply_recipe", "Run a saved .ripdeluxe.json recipe to batch-export assets")
    ]

    public init() {}

    // MARK: - Stdio Transport

    public static func runStdio() -> Never {
        let server = RipDeluxeMCPServer()
        let stdout = FileHandle.standardOutput

        while let line = readLine(strippingNewline: true) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            if let response = server.handleRequestLine(trimmed),
               let data = (response + "\n").data(using: .utf8) {
                stdout.write(data)
                fflush(Darwin.stdout)
            }
        }
        exit(0)
    }

    // MARK: - JSON-RPC Dispatch

    public func handleRequestLine(_ line: String) -> String? {
        guard let data = line.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return makeErrorResponse(id: nil, code: -32700, message: "Parse error")
        }

        let id = json["id"]
        guard let method = json["method"] as? String else {
            return makeErrorResponse(id: id, code: -32600, message: "Invalid Request: missing method")
        }

        let params = json["params"] as? [String: Any] ?? [:]

        if method.hasPrefix("notifications/") || id == nil {
            return nil
        }

        switch method {
        case "initialize":
            let requestedVersion = params["protocolVersion"] as? String
            let negotiatedVersion = (requestedVersion == "2025-03-26" || requestedVersion == "2024-11-05")
                ? requestedVersion!
                : Self.protocolVersion
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
            return makeResultResponse(id: id, result: [
                "protocolVersion": negotiatedVersion,
                "capabilities": ["tools": [:]],
                "serverInfo": [
                    "name": Self.serverName,
                    "version": version
                ]
            ])

        case "ping":
            return makeResultResponse(id: id, result: [:])

        case "tools/list":
            return makeResultResponse(id: id, result: ["tools": toolDefinitions()])

        case "tools/call":
            guard let name = params["name"] as? String else {
                return makeErrorResponse(id: id, code: -32602, message: "Invalid params: missing tool name")
            }
            let args = params["arguments"] as? [String: Any] ?? [:]
            return makeResultResponse(id: id, result: executeTool(name: name, arguments: args))

        default:
            return makeErrorResponse(id: id, code: -32601, message: "Method not found: \(method)")
        }
    }

    // MARK: - Tool Dispatch

    private func executeTool(name: String, arguments: [String: Any]) -> [String: Any] {
        do {
            switch name {
            case "inspect_binary":
                return toolSuccess(try handleInspectBinary(arguments))
            case "scan_entropy_and_signatures":
                return toolSuccess(try handleScanEntropyAndSignatures(arguments))
            case "find_palettes":
                return toolSuccess(try handleFindPalettes(arguments))
            case "render_planar":
                return try handleRenderPlanar(arguments)
            case "extract_container":
                return toolSuccess(try handleExtractContainer(arguments))
            case "export_audio":
                return toolSuccess(try handleExportAudio(arguments))
            case "apply_recipe":
                return toolSuccess(try handleApplyRecipe(arguments))
            default:
                return toolError("Unknown tool: \(name)")
            }
        } catch {
            return toolError(error.localizedDescription)
        }
    }

    private func handleInspectBinary(_ args: [String: Any]) throws -> [String: Any] {
        let source = try loadSource(args)
        let hits = SignatureScanner.scan(source: source)
        let palettes = PaletteScanner.scan(source: source, limit: 10)

        var payload: [String: Any] = [
            "file_name": source.fileName,
            "size_bytes": source.count,
            "sha256": source.sha256Hex,
            "container_kind": source.containerKind.displayName,
            "signature_hits": hits.count,
            "candidate_palettes": palettes.count
        ]

        if let adf = source.adfInfo {
            payload["adf"] = [
                "is_hd": adf.geometry.isHD,
                "total_tracks": adf.geometry.totalTracks,
                "bytes_per_track": adf.geometry.bytesPerTrack,
                "classification": adf.classification.displayName,
                "boot_magic": adf.bootMagic,
                "boot_checksum_valid": adf.bootChecksumValid,
                "boot_strings": adf.bootStrings
            ]
        }

        return payload
    }

    private func handleScanEntropyAndSignatures(_ args: [String: Any]) throws -> [String: Any] {
        let source = try loadSource(args)
        let blockSize = max(64, min(16384, (args["block_size"] as? Int) ?? 512))
        let includeBlocks = (args["include_entropy_blocks"] as? Bool) ?? false

        let blocks = EntropyScanner.scan(data: source.data, blockSize: blockSize)
        var classCounts: [String: Int] = [:]
        var sumEntropy = 0.0
        for b in blocks {
            classCounts[b.classification.rawValue, default: 0] += 1
            sumEntropy += b.entropy
        }

        let hits = SignatureScanner.scan(source: source).map { hit -> [String: Any] in
            var dict: [String: Any] = [
                "kind": hit.kind.displayName,
                "offset": hit.offset,
                "offset_hex": BinarySource.formatHexOffset(hit.offset),
                "title": hit.title,
                "detail": hit.detail
            ]
            if let length = hit.length {
                dict["length"] = length
            }
            return dict
        }

        var payload: [String: Any] = [
            "size_bytes": source.count,
            "block_size": blockSize,
            "total_blocks": blocks.count,
            "mean_entropy": blocks.isEmpty ? 0.0 : ((sumEntropy / Double(blocks.count)) * 1000).rounded() / 1000,
            "classification_counts": classCounts,
            "hits": hits
        ]

        if includeBlocks {
            payload["entropy_blocks"] = blocks.map { [
                "offset": $0.offset,
                "length": $0.length,
                "entropy": $0.entropy,
                "zero_fraction": $0.zeroFraction,
                "classification": $0.classification.rawValue
            ] }
        }

        return payload
    }

    private func handleFindPalettes(_ args: [String: Any]) throws -> [String: Any] {
        let source = try loadSource(args)
        let nearOffset = optionalInt(args, "near_offset")
        let limit = max(1, min(100, (args["limit"] as? Int) ?? 20))
        let palettes = PaletteScanner.scan(source: source, nearOffset: nearOffset, limit: limit)

        return [
            "count": palettes.count,
            "palettes": palettes.map { pal in
                [
                    "offset": pal.offset,
                    "offset_hex": BinarySource.formatHexOffset(pal.offset),
                    "source": pal.sourceKind.rawValue,
                    "color_count": pal.colorCount,
                    "score": pal.score,
                    "label": pal.label,
                    "colors_amiga": pal.colors.map(\.amigaHex),
                    "colors_hex": pal.colors.map(\.hexRGB)
                ]
            }
        ]
    }

    private func handleRenderPlanar(_ args: [String: Any]) throws -> [String: Any] {
        let source = try loadSource(args)
        let offset = try requiredInt(args, "offset")
        let width = try requiredInt(args, "width")
        let height = try requiredInt(args, "height")
        let bitplanes = (args["bitplanes"] as? Int) ?? 5
        let layoutRaw = (args["layout"] as? String) ?? PlanarLayout.sequential.rawValue
        guard let layout = PlanarLayout(rawValue: layoutRaw) else {
            throw MCPToolError.message("Invalid layout '\(layoutRaw)'. Valid: \(PlanarLayout.allCases.map(\.rawValue).joined(separator: ", "))")
        }

        guard offset >= 0 && offset < source.count else {
            throw MCPToolError.message("Offset \(BinarySource.formatHexOffset(offset)) is out of range (0..<\(source.count)).")
        }

        let modulo = (args["modulo"] as? Int) ?? 0
        let frameCount = (args["frame_count"] as? Int) ?? 1
        let gridColumns = (args["grid_columns"] as? Int) ?? 1
        let recordStride = (args["record_stride"] as? Int) ?? 0
        let skipCtrl = (args["skip_sprite_control_words"] as? Bool) ?? false
        let returnImage = (args["return_image"] as? Bool) ?? true

        let paletteSource = try parsePaletteSource(args, defaultCount: 1 << layout.effectiveBitplanes(requested: bitplanes))

        let params = PlanarParams(
            offset: offset,
            width: width,
            height: height,
            bitplanes: bitplanes,
            layout: layout,
            modulo: modulo,
            frameCount: frameCount,
            gridColumns: gridColumns,
            recordStride: recordStride,
            skipSpriteControlWords: skipCtrl,
            paletteSource: paletteSource
        )

        let decoded = PlanarDecoder.decode(source: source, params: params)
        guard let cgImage = decoded.makeCGImage(),
              let pngData = HeadlessRenderer.pngData(from: cgImage) else {
            throw MCPToolError.message("Failed to render planar image.")
        }

        var info: [String: Any] = [
            "offset": offset,
            "offset_hex": BinarySource.formatHexOffset(offset),
            "width": decoded.width,
            "height": decoded.height,
            "bitplanes": decoded.bitplanes,
            "layout": layout.rawValue,
            "frame_count": decoded.frameCount,
            "grid_columns": decoded.gridColumns,
            "single_frame_bytes": decoded.singleFrameBytes,
            "bytes_consumed": decoded.bytesConsumed,
            "png_bytes": pngData.count,
            "palette_hex": decoded.palette.map(\.hexRGB)
        ]

        if let outPath = args["output_path"] as? String, !outPath.isEmpty {
            let outURL = URL(fileURLWithPath: outPath)
            try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try pngData.write(to: outURL, options: .atomic)
            info["png_output_path"] = outURL.path
        }

        if let iffPath = args["iff_output_path"] as? String, !iffPath.isEmpty {
            let iffData = try IFFWriter.encodeILBM(
                width: decoded.width,
                height: decoded.height,
                nPlanes: decoded.bitplanes,
                palette: decoded.palette,
                indexedPixels: decoded.indexedPixels,
                maskPixels: decoded.maskPixels
            )
            let iffURL = URL(fileURLWithPath: iffPath)
            try FileManager.default.createDirectory(at: iffURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try iffData.write(to: iffURL, options: .atomic)
            info["iff_output_path"] = iffURL.path
            info["iff_bytes"] = iffData.count
        }

        let jsonText = prettyJSON(info)
        var content: [[String: Any]] = [
            ["type": "text", "text": jsonText]
        ]
        if returnImage {
            content.append([
                "type": "image",
                "mimeType": "image/png",
                "data": pngData.base64EncodedString()
            ])
        }

        return [
            "content": content,
            "isError": false
        ]
    }

    private func handleExtractContainer(_ args: [String: Any]) throws -> [String: Any] {
        let source = try loadSource(args)
        let offset = try requiredInt(args, "offset")
        let outputPath = try requiredString(args, "output_path")

        let length: Int
        if let explicitLen = optionalInt(args, "length"), explicitLen > 0 {
            length = explicitLen
        } else if let detected = SignatureScanner.scan(source: source).first(where: { $0.offset == offset }),
                  let detectedLen = detected.length {
            length = detectedLen
        } else {
            throw MCPToolError.message("Could not auto-determine container length at \(BinarySource.formatHexOffset(offset)); supply explicit 'length'.")
        }

        guard let slice = source.slice(offset: offset, length: length) else {
            throw MCPToolError.message("Range \(BinarySource.formatHexOffset(offset)) + \(length) B exceeds file size \(source.count) B.")
        }

        let outURL = URL(fileURLWithPath: outputPath)
        try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try slice.write(to: outURL, options: .atomic)

        return [
            "offset": offset,
            "offset_hex": BinarySource.formatHexOffset(offset),
            "bytes_written": slice.count,
            "output_path": outURL.path
        ]
    }

    private func handleExportAudio(_ args: [String: Any]) throws -> [String: Any] {
        let source = try loadSource(args)
        let offset = try requiredInt(args, "offset")
        let length = try requiredInt(args, "length")
        let period = (args["period"] as? Int) ?? 358
        let clockRaw = (args["clock"] as? String)?.lowercased() ?? "pal"
        let clock: PaulaClock = (clockRaw == "ntsc") ? .ntsc : .pal
        let volume = min(max((args["volume"] as? Int) ?? 64, 0), 64)
        let loopEnabled = (args["loop"] as? Bool) ?? false
        let loopStart = max(0, (args["loop_start"] as? Int) ?? 0)
        let loopLength = max(0, (args["loop_length"] as? Int) ?? 0)
        let name = (args["name"] as? String) ?? "sample"

        guard let pcm = source.slice(offset: offset, length: length) else {
            throw MCPToolError.message("Audio range \(BinarySource.formatHexOffset(offset)) + \(length) B exceeds file size \(source.count) B.")
        }

        let sampleRate = PaulaAudio.roundedSampleRate(period: period, clock: clock)
        var outputs: [String: Any] = [:]

        if let svxPath = args["svx_output_path"] as? String, !svxPath.isEmpty {
            let svx = IFFWriter.encode8SVX(
                pcmSigned: pcm,
                sampleRate: sampleRate,
                volume64: volume,
                name: name,
                loopEnabled: loopEnabled,
                loopStart: loopStart,
                loopLength: loopLength
            )
            let url = URL(fileURLWithPath: svxPath)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try svx.write(to: url, options: .atomic)
            outputs["svx_output_path"] = url.path
            outputs["svx_bytes"] = svx.count
        }

        if let wavPath = args["wav_output_path"] as? String, !wavPath.isEmpty {
            let wav = WAVWriter.encodeWAV(pcmSigned: pcm, sampleRate: sampleRate)
            let url = URL(fileURLWithPath: wavPath)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try wav.write(to: url, options: .atomic)
            outputs["wav_output_path"] = url.path
            outputs["wav_bytes"] = wav.count
        }

        outputs["offset"] = offset
        outputs["length"] = length
        outputs["period"] = period
        outputs["clock"] = clock.rawValue
        outputs["sample_rate_hz"] = sampleRate
        outputs["volume"] = volume
        outputs["loop"] = loopEnabled
        return outputs
    }

    private func handleApplyRecipe(_ args: [String: Any]) throws -> [String: Any] {
        let binaryPath = try requiredString(args, "binary_path")
        let recipePath = try requiredString(args, "recipe_path")
        let outputDir = try requiredString(args, "output_dir")

        let source = try BinarySource.load(contentsOf: URL(fileURLWithPath: binaryPath))
        let recipeData = try Data(contentsOf: URL(fileURLWithPath: recipePath))
        let recipe = try RipRecipe.decodeJSON(recipeData)
        let items = try RipRecipeRunner.apply(
            recipe: recipe,
            to: source,
            outputDirectory: URL(fileURLWithPath: outputDir, isDirectory: true)
        )

        return [
            "exported_count": items.count,
            "items": items.map { [
                "name": $0.name,
                "kind": $0.kind,
                "output_paths": $0.outputPaths
            ] }
        ]
    }

    // MARK: - Tool Schema Definitions

    private func toolDefinitions() -> [[String: Any]] {
        [
            [
                "name": "inspect_binary",
                "description": "Inspect file size, SHA-256, ADF geometry (DOS vs NDOS trackloader), and signature counts.",
                "inputSchema": [
                    "type": "object",
                    "required": ["path"],
                    "properties": [
                        "path": ["type": "string", "description": "Absolute path to .adf, .bin, .rom, or raw dump"]
                    ]
                ]
            ],
            [
                "name": "scan_entropy_and_signatures",
                "description": "Compute Shannon entropy profile and scan for embedded FORM ILBM/PBM/8SVX, AmigaDOS HUNK, tracker modules, Copper lists, and packer signatures.",
                "inputSchema": [
                    "type": "object",
                    "required": ["path"],
                    "properties": [
                        "path": ["type": "string"],
                        "block_size": ["type": "integer", "description": "Entropy block size in bytes (default 512)"],
                        "include_entropy_blocks": ["type": "boolean", "description": "Include per-block entropy array"]
                    ]
                ]
            ],
            [
                "name": "find_palettes",
                "description": "Scan for and rank candidate 12-bit OCS $0RGB palettes, Copper COLORxx lists, and ILBM CMAP chunks.",
                "inputSchema": [
                    "type": "object",
                    "required": ["path"],
                    "properties": [
                        "path": ["type": "string"],
                        "near_offset": ["type": "integer", "description": "Optional byte offset to rank nearby palettes first"],
                        "limit": ["type": "integer", "description": "Max palettes to return (default 20)"]
                    ]
                ]
            ],
            [
                "name": "render_planar",
                "description": "Decode raw Amiga planar graphics, BOBs+masks, hardware/attached sprites, or 1-bpl fonts. Returns an inline PNG image for visual inspection and optionally writes .png / .iff files.",
                "inputSchema": [
                    "type": "object",
                    "required": ["path", "offset", "width", "height"],
                    "properties": [
                        "path": ["type": "string"],
                        "offset": ["type": "integer", "description": "Byte offset (supports decimal or integer)"],
                        "width": ["type": "integer"],
                        "height": ["type": "integer"],
                        "bitplanes": ["type": "integer", "description": "1..6 (default 5)"],
                        "layout": ["type": "string", "enum": PlanarLayout.allCases.map(\.rawValue)],
                        "modulo": ["type": "integer", "description": "Extra bytes after each row (default 0)"],
                        "frame_count": ["type": "integer", "description": "Number of consecutive frames/glyphs (default 1)"],
                        "grid_columns": ["type": "integer", "description": "Sheet columns (default 1)"],
                        "record_stride": ["type": "integer", "description": "Bytes between consecutive frames (0 = auto)"],
                        "skip_sprite_control_words": ["type": "boolean"],
                        "palette_mode": ["type": "string", "enum": ["grayscale", "workbench", "offset", "inline", "fixed"]],
                        "palette_offset": ["type": "integer", "description": "Absolute offset for 'offset' mode or relative offset for 'inline' mode"],
                        "palette_colors": ["type": "integer", "description": "Color count for 'offset'/'inline' mode"],
                        "palette_hex": ["type": "array", "items": ["type": "string"], "description": "Optional array of #RRGGBB or $0RGB colors for 'fixed' mode"],
                        "output_path": ["type": "string", "description": "Optional .png output path"],
                        "iff_output_path": ["type": "string", "description": "Optional .iff ILBM output path"],
                        "return_image": ["type": "boolean", "description": "Include base64 PNG image block (default true)"]
                    ]
                ]
            ],
            [
                "name": "extract_container",
                "description": "Safely extract an embedded FORM or HUNK byte slice to a standalone file.",
                "inputSchema": [
                    "type": "object",
                    "required": ["path", "offset", "output_path"],
                    "properties": [
                        "path": ["type": "string"],
                        "offset": ["type": "integer"],
                        "length": ["type": "integer", "description": "Optional explicit length (auto-detected if omitted)"],
                        "output_path": ["type": "string"]
                    ]
                ]
            ],
            [
                "name": "export_audio",
                "description": "Slice raw 8-bit signed Paula PCM audio and export as Amiga IFF 8SVX and/or WAV using PAL/NTSC period math.",
                "inputSchema": [
                    "type": "object",
                    "required": ["path", "offset", "length"],
                    "properties": [
                        "path": ["type": "string"],
                        "offset": ["type": "integer"],
                        "length": ["type": "integer"],
                        "period": ["type": "integer", "description": "Paula period (default 358 -> 9908 Hz PAL)"],
                        "clock": ["type": "string", "enum": ["pal", "ntsc"]],
                        "volume": ["type": "integer", "description": "0..64 (default 64)"],
                        "loop": ["type": "boolean"],
                        "loop_start": ["type": "integer"],
                        "loop_length": ["type": "integer"],
                        "name": ["type": "string"],
                        "svx_output_path": ["type": "string"],
                        "wav_output_path": ["type": "string"]
                    ]
                ]
            ],
            [
                "name": "apply_recipe",
                "description": "Apply a saved .ripdeluxe.json recipe to batch-export all bookmarked assets from a binary.",
                "inputSchema": [
                    "type": "object",
                    "required": ["binary_path", "recipe_path", "output_dir"],
                    "properties": [
                        "binary_path": ["type": "string"],
                        "recipe_path": ["type": "string"],
                        "output_dir": ["type": "string"]
                    ]
                ]
            ]
        ]
    }

    // MARK: - Helpers

    private enum MCPToolError: LocalizedError {
        case message(String)
        var errorDescription: String? {
            switch self { case .message(let msg): msg }
        }
    }

    private func loadSource(_ args: [String: Any]) throws -> BinarySource {
        let path = try requiredString(args, "path")
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw MCPToolError.message("File not found: \(path)")
        }
        return try BinarySource.load(contentsOf: url)
    }

    private func parsePaletteSource(_ args: [String: Any], defaultCount: Int) throws -> PaletteSource {
        let mode = (args["palette_mode"] as? String)?.lowercased() ?? "grayscale"
        let count = (args["palette_colors"] as? Int) ?? defaultCount
        switch mode {
        case "grayscale":
            return .grayscale
        case "workbench":
            return .workbenchPreset
        case "offset":
            let off = try requiredInt(args, "palette_offset")
            return .offset(off, count: count)
        case "inline":
            let rel = try requiredInt(args, "palette_offset")
            return .inlinePerRecord(relativeOffset: rel, count: count)
        case "fixed":
            let rawColors = (args["palette_hex"] as? [String]) ?? []
            let parsed = rawColors.compactMap(parseColorHex)
            return .fixed(parsed.isEmpty ? RGBColor.grayscale(count: defaultCount) : parsed)
        default:
            return .grayscale
        }
    }

    private func parseColorHex(_ raw: String) -> RGBColor? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("$"), let word = UInt16(trimmed.dropFirst(), radix: 16) {
            return RGBColor(amiga12Bit: word)
        }
        let cleaned = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        if cleaned.count == 3, let word = UInt16(cleaned, radix: 16) {
            return RGBColor(amiga12Bit: word)
        }
        if cleaned.count == 6, let rgb = UInt32(cleaned, radix: 16) {
            return RGBColor(
                r: UInt8((rgb >> 16) & 0xFF),
                g: UInt8((rgb >> 8) & 0xFF),
                b: UInt8(rgb & 0xFF)
            )
        }
        return nil
    }

    private func requiredString(_ args: [String: Any], _ key: String) throws -> String {
        guard let value = args[key] as? String, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw MCPToolError.message("Missing required argument '\(key)'.")
        }
        return value
    }

    private func requiredInt(_ args: [String: Any], _ key: String) throws -> Int {
        if let value = optionalInt(args, key) { return value }
        throw MCPToolError.message("Missing required integer argument '\(key)'.")
    }

    private func optionalInt(_ args: [String: Any], _ key: String) -> Int? {
        if let v = args[key] as? Int { return v }
        if let v = args[key] as? Double { return Int(v) }
        if let v = args[key] as? String { return BinarySource.parseHexOrDecimal(v) }
        return nil
    }

    private func prettyJSON(_ payload: Any) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
           let string = String(data: data, encoding: .utf8) {
            return string
        }
        return "{}"
    }

    private func toolSuccess(_ payload: Any) -> [String: Any] {
        [
            "content": [["type": "text", "text": prettyJSON(payload)]],
            "isError": false
        ]
    }

    private func toolError(_ message: String) -> [String: Any] {
        [
            "content": [["type": "text", "text": message]],
            "isError": true
        ]
    }

    private func makeResultResponse(id: Any?, result: Any) -> String? {
        serialize([
            "jsonrpc": "2.0",
            "id": id ?? NSNull(),
            "result": result
        ])
    }

    private func makeErrorResponse(id: Any?, code: Int, message: String) -> String? {
        serialize([
            "jsonrpc": "2.0",
            "id": id ?? NSNull(),
            "error": ["code": code, "message": message]
        ])
    }

    private func serialize(_ object: [String: Any]) -> String? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }
        return string
    }
}

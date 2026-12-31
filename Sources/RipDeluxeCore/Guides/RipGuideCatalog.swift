import Foundation

public enum RipGuideTrackID: String, CaseIterable, Codable, Identifiable, Sendable {
    case quickstart
    case amegas
    case fieldManual

    public var id: String { rawValue }

    public var shortTitle: String {
        switch self {
        case .quickstart: return "Quickstart"
        case .amegas: return "Amegas"
        case .fieldManual: return "Field Manual"
        }
    }
}

public enum RipGuideAction: Equatable, Codable, Sendable {
    case applyPlanar(PlanarParams, zoom: Int, showGrid: Bool)
    case applyAudio(PaulaAudioParams)
    case jumpVisualOffset(Int)
    case jumpHex(Int)
}

public struct RipGuideStep: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let stepNumber: Int
    public let title: String
    public let tag: String
    public let goal: String
    public let howToSpot: String
    public let trySteps: [String]
    public let shortcutHint: String?
    public let action: RipGuideAction?
    public let bookmarkName: String?

    public init(
        id: String,
        stepNumber: Int,
        title: String,
        tag: String,
        goal: String,
        howToSpot: String,
        trySteps: [String],
        shortcutHint: String? = nil,
        action: RipGuideAction? = nil,
        bookmarkName: String? = nil
    ) {
        self.id = id
        self.stepNumber = stepNumber
        self.title = title
        self.tag = tag
        self.goal = goal
        self.howToSpot = howToSpot
        self.trySteps = trySteps
        self.shortcutHint = shortcutHint
        self.action = action
        self.bookmarkName = bookmarkName
    }
}

public struct RipGuideTrack: Identifiable, Codable, Sendable, Equatable {
    public let id: RipGuideTrackID
    public let title: String
    public let subtitle: String
    public let steps: [RipGuideStep]
}

public enum RipGuideCatalog {
    public static func looksLikeAmegasADF(_ source: BinarySource) -> Bool {
        source.count == ADFGeometry.dd.totalBytes && source.asciiTag(at: 0x057B38) == "FORM"
    }

    public static var tracks: [RipGuideTrack] {
        [quickstartTrack, amegasTrack, fieldManualTrack]
    }

    public static func track(for id: RipGuideTrackID) -> RipGuideTrack {
        tracks.first { $0.id == id } ?? quickstartTrack
    }

    public static func defaultStepID(for id: RipGuideTrackID) -> String {
        track(for: id).steps.first?.id ?? ""
    }

    // MARK: - Track 1: Practice Disk Quickstart

    private static var quickstartTrack: RipGuideTrack {
        let L = PracticeDiskGenerator.layout
        return RipGuideTrack(
            id: .quickstart,
            title: "Practice Disk",
            subtitle: "Learn every RipDeluxe workflow in 6 hands-on steps using the built-in synthetic binary.",
            steps: [
                RipGuideStep(
                    id: "qs-1-ilbm",
                    stepNumber: 1,
                    title: "Scout & Carve Embedded IFF",
                    tag: "Scout",
                    goal: "Locate and extract the embedded FORM ILBM image using the Entropy strip and Detected list.",
                    howToSpot: "Standard Amiga containers start with 'FORM' followed by a 4-byte length and type ('ILBM', '8SVX', 'PBM '). RipDeluxe lists them automatically in the left Scout sidebar.",
                    trySteps: [
                        "Click Apply Step to jump directly to the carved FORM ILBM header.",
                        "Look at the Hex bar below — you will see 'FORM' and 'ILBM' bytes highlighted.",
                        "Right-click the 'IFF ILBM' row in Detected and pick Extract File… to save it cleanly."
                    ],
                    shortcutHint: "Click Detected row → Extract File…",
                    action: .jumpHex(L.ilbmOffset),
                    bookmarkName: "practice_splash_ilbm"
                ),
                RipGuideStep(
                    id: "qs-2-tiles",
                    stepNumber: 2,
                    title: "Sequential Tiles & Inline Palettes",
                    tag: "Planar",
                    goal: "Decode 4 consecutive 32×32 tiles where each tile carries its own 16-color $0RGB palette.",
                    howToSpot: "Raw tiles have no header. Once you lock width, height, and bitplanes, repeating bands of 32 or 64 bytes right after each bitmap are usually inline 12-bit $0RGB palettes.",
                    trySteps: [
                        "Click Apply Step to load 4 frames in a 4-column sheet with Stride 544 B.",
                        "Notice the Inline palette source (+512 B, 16 colors) colors each tile uniquely.",
                        "Toggle Grid in the footer or press ⌥←/⌥→ to inspect stride alignment."
                    ],
                    shortcutHint: "←/→ ±1 B · ⇧←/→ ±Row · ⌥←/→ ±Frame",
                    action: .applyPlanar(
                        PlanarParams(
                            offset: L.tilesOffset,
                            width: 32,
                            height: 32,
                            bitplanes: 4,
                            layout: .sequential,
                            modulo: 0,
                            frameCount: 4,
                            gridColumns: 4,
                            recordStride: L.tileRecordStride,
                            paletteSource: .inlinePerRecord(relativeOffset: L.tilePaletteRelOffset, count: 16)
                        ),
                        zoom: 4,
                        showGrid: true
                    ),
                    bookmarkName: "practice_tiles"
                ),
                RipGuideStep(
                    id: "qs-3-bobs",
                    stepNumber: 3,
                    title: "BOBs with Blitter Masks",
                    tag: "BOB",
                    goal: "View 4 animated 32×16 BOB frames alongside their 1-bitplane blitter cookie-cut mask.",
                    howToSpot: "When a sequential sprite bank looks shifted every frame or has a solid silhouette ghost between frames, add a mask plane by switching Layout to BOB + Mask.",
                    trySteps: [
                        "Click Apply Step to decode 4 frames using BOB + Mask with Highlight mask enabled.",
                        "Dimmed purple areas are transparent background pixels masked out by the blitter.",
                        "Click Edit in PixDeluxe (⌘E) to export a clean IFF ILBM carrying the mask plane."
                    ],
                    shortcutHint: "⌘E Edit in PixDeluxe",
                    action: .applyPlanar(
                        PlanarParams(
                            offset: L.bobOffset,
                            width: 32,
                            height: 16,
                            bitplanes: 4,
                            layout: .bobWithMask,
                            frameCount: 4,
                            gridColumns: 4,
                            recordStride: L.bobRecordStride,
                            paletteSource: .offset(L.bobPaletteOffset, count: 16),
                            showMaskOverlay: true
                        ),
                        zoom: 4,
                        showGrid: true
                    ),
                    bookmarkName: "practice_bob_frames"
                ),
                RipGuideStep(
                    id: "qs-4-sprites",
                    stepNumber: 4,
                    title: "2-bpl Hardware Sprites",
                    tag: "Sprite",
                    goal: "Unpack an 8-frame rotating 16×16 Amiga hardware sprite bank.",
                    howToSpot: "Hardware sprites are always 16 px wide and 2 bitplanes deep (4 bytes per scanline: plane 0 word + plane 1 word). Attached pairs stack two sprites for 16 colors.",
                    trySteps: [
                        "Click Apply Step to render all 8 rotating frames in a single row.",
                        "Try toggling 'Skip control words' in the inspector to see how DMA headers affect alignment."
                    ],
                    shortcutHint: "1–6 change bitplanes",
                    action: .applyPlanar(
                        PlanarParams(
                            offset: L.spritesOffset,
                            width: 16,
                            height: 16,
                            bitplanes: 2,
                            layout: .hardwareSprite2Bpl,
                            frameCount: 8,
                            gridColumns: 8,
                            paletteSource: .workbenchPreset
                        ),
                        zoom: 4,
                        showGrid: true
                    ),
                    bookmarkName: "practice_sprites"
                ),
                RipGuideStep(
                    id: "qs-5-font",
                    stepNumber: 5,
                    title: "1-bpl Bitmap Font",
                    tag: "Font",
                    goal: "Extract 16 crisp 8×7 hexadecimal bitmap font glyphs.",
                    howToSpot: "Tiny high-contrast repeating bands in entropy ~3–5 often hide 1-bpl fonts stored as 7 or 8 bytes per glyph.",
                    trySteps: [
                        "Click Apply Step to inspect glyphs 0–F arranged in an 8×2 sheet.",
                        "Use [ and ] when hunting unknown fonts to step width in 8-pixel increments."
                    ],
                    shortcutHint: "[ / ] adjust width",
                    action: .applyPlanar(
                        PlanarParams(
                            offset: L.fontOffset,
                            width: 8,
                            height: 7,
                            bitplanes: 1,
                            layout: .bitmapFont1Bpl,
                            frameCount: 16,
                            gridColumns: 8,
                            paletteSource: .grayscale
                        ),
                        zoom: 5,
                        showGrid: true
                    ),
                    bookmarkName: "practice_font_8x7"
                ),
                RipGuideStep(
                    id: "qs-6-audio",
                    stepNumber: 6,
                    title: "Paula Audio Loop & Export",
                    tag: "Audio",
                    goal: "Audition a raw 8-bit signed PCM chiptune loop at authentic PAL Paula pitch and export it.",
                    howToSpot: "Audio regions show up in orange on the entropy bar (~6–7 bits/byte) with smooth periodic ripples in the waveform viewer.",
                    trySteps: [
                        "Click Apply Step to switch to Audio mode with Loop enabled at period 500 (7,094 Hz PAL).",
                        "Press Space to audition the seamless loop; drag inside the waveform to test loop start points.",
                        "Use Export → IFF 8SVX / WAV or Open in AuDeluxe."
                    ],
                    shortcutHint: "Space Play/Stop · ⌘L Loop",
                    action: .applyAudio(
                        PaulaAudioParams(
                            offset: L.musicOffset,
                            length: L.musicLength,
                            period: 500,
                            clock: .pal,
                            volume: 64,
                            loopEnabled: true
                        )
                    ),
                    bookmarkName: "practice_music_loop"
                )
            ]
        )
    }

    // MARK: - Track 2: Amegas (1987) Real-World Dissection

    private static var amegasTrack: RipGuideTrack {
        RipGuideTrack(
            id: .amegas,
            title: "Amegas (1987)",
            subtitle: "Walk through every raw asset inside the 880 KB Amegas ADF — no Python scripts required.",
            steps: [
                RipGuideStep(
                    id: "am-1-map",
                    stepNumber: 1,
                    title: "Why Everything Appears Twice",
                    tag: "Map",
                    goal: "Understand why the entropy strip and Detected list look mirrored on the Amegas disk.",
                    howToSpot: "Amegas packs two full builds on one 880 KB floppy: NTSC in the first half (Tracks 1–79, 0x001600) and PAL in the second half (Tracks 90–159, 0x07D400). Gray = empty tracks, Blue = tables, Teal = graphics/code, Orange = raw Paula audio, Pink = packed bytes.",
                    trySteps: [
                        "Hover over the Entropy strip to read Track numbers, offsets, and what kind of bytes live under your cursor.",
                        "Use the All / Visual / Audio / Palette / Data filter pills to separate IFF screens, Paula audio, Copper palettes, and level HUNKs.",
                        "Click Apply Step to jump to the start of the PAL build (0x07D400)."
                    ],
                    shortcutHint: "Hover or drag Entropy strip to inspect tracks",
                    action: .jumpVisualOffset(0x07D400),
                    bookmarkName: "amegas_pal_build"
                ),
                RipGuideStep(
                    id: "am-2-ilbm",
                    stepNumber: 2,
                    title: "Native Deluxe Paint Screens",
                    tag: "Visual",
                    goal: "Preview and carve the 3 intact FORM ILBM screens (NTSC backdrop, Stage 1 splash, PAL backdrop).",
                    howToSpot: "Click the Visual pill in Detected — you will see IFF Image #1 (NTSC, 0x0343A4), #2 (Stage 1 splash at Track 63, 0x057B38), and #3 (PAL, 0x0B0178). Clicking any row decodes it directly in the canvas.",
                    trySteps: [
                        "Click IFF Image #2 in Detected to preview the 320×200 Stage 1 splash right in the visualizer.",
                        "Right-click any IFF Image row → Extract File… to save the original untouched bytes.",
                        "Check PALETTE → Scan Nearby to borrow its CMAP colors for raw planar graphics."
                    ],
                    action: .jumpHex(0x057B38),
                    bookmarkName: "amegas_stage1_splash"
                ),
                RipGuideStep(
                    id: "am-3-tiles",
                    stepNumber: 3,
                    title: "12 Background Tiles + Palettes",
                    tag: "Tiles",
                    goal: "Decode raw headerless tiles that do not appear in the Detected list.",
                    howToSpot: "Unlike IFF screens or HUNKs, game tiles, BOBs, sprites, and fonts have no file headers — so you find them with the Planar Canvas. At 0x0A8BB8 sit 12 records of 784 B: 720 B of 32×36 5-bpl pixels + 64 B of $0RGB palette.",
                    trySteps: [
                        "Click Apply Step to render the complete 12-tile sheet (384×36) in authentic OCS colors.",
                        "Press Bookmark (⌘B) to save this preset into a reproducible .ripdeluxe.json recipe.",
                        "Click Edit in PixDeluxe (⌘E) to open the ripped sheet directly as an IFF ILBM."
                    ],
                    shortcutHint: "⌘B Bookmark · ⌘E PixDeluxe",
                    action: .applyPlanar(
                        PlanarParams(
                            offset: 0x0A8BB8,
                            width: 32,
                            height: 36,
                            bitplanes: 5,
                            layout: .sequential,
                            frameCount: 12,
                            gridColumns: 12,
                            recordStride: 784,
                            paletteSource: .inlinePerRecord(relativeOffset: 720, count: 32)
                        ),
                        zoom: 2,
                        showGrid: true
                    ),
                    bookmarkName: "amegas_bg_tiles"
                ),
                RipGuideStep(
                    id: "am-4-paddle",
                    stepNumber: 4,
                    title: "41 Paddle BOBs + Masks",
                    tag: "BOB",
                    goal: "Decode the 'prv'87 Paddle' animation and explosion frames with blitter masks.",
                    howToSpot: "After a 1,020 B header at 0x09AEE4, each 960 B frame stores 64×20 pixels across 5 sequential bitplanes (800 B) plus 1 blitter mask plane (160 B).",
                    trySteps: [
                        "Click Apply Step to load all 41 frames in an 8-column sheet with tile 0's palette at 0x0A8E88.",
                        "Toggle 'Highlight mask' in the inspector to verify the blitter cookie-cut silhouette."
                    ],
                    action: .applyPlanar(
                        PlanarParams(
                            offset: 0x09B2E0,
                            width: 64,
                            height: 20,
                            bitplanes: 5,
                            layout: .bobWithMask,
                            frameCount: 41,
                            gridColumns: 8,
                            recordStride: 960,
                            paletteSource: .offset(0x0A8E88, count: 32),
                            showMaskOverlay: true
                        ),
                        zoom: 2,
                        showGrid: true
                    ),
                    bookmarkName: "amegas_paddle_bobs"
                ),
                RipGuideStep(
                    id: "am-5-sprites",
                    stepNumber: 5,
                    title: "Hardware Sprite Bank (54 Frames)",
                    tag: "Sprite",
                    goal: "View 54 frames of 16×16 2-bitplane rotating sphere hardware sprites.",
                    howToSpot: "Three 3,456 B banks start at 0x0AB078. Dividing 3,456 B by 64 B (16 rows × 2 words) yields exactly 54 hardware sprite frames per bank.",
                    trySteps: [
                        "Click Apply Step to display bank 0 as a 9×6 grid.",
                        "Step Offset +3456 bytes to view banks 1 and 2."
                    ],
                    action: .applyPlanar(
                        PlanarParams(
                            offset: 0x0AB078,
                            width: 16,
                            height: 16,
                            bitplanes: 2,
                            layout: .hardwareSprite2Bpl,
                            frameCount: 54,
                            gridColumns: 9,
                            paletteSource: .workbenchPreset
                        ),
                        zoom: 3,
                        showGrid: true
                    ),
                    bookmarkName: "amegas_sprites_bank0"
                ),
                RipGuideStep(
                    id: "am-6-font",
                    stepNumber: 6,
                    title: "Bitmap Font (49 Glyphs)",
                    tag: "Font",
                    goal: "Rip the compact 8×7 HUD font ('0–9', '1UP', '2UP', 'A–Z').",
                    howToSpot: "The font bank starts at 0x082404 and occupies just 344 bytes (49 glyphs × 7 bytes each).",
                    trySteps: [
                        "Click Apply Step to view all 49 glyphs in a crisp 16-column sheet.",
                        "Export as PNG or IFF ILBM for reuse in custom demos."
                    ],
                    action: .applyPlanar(
                        PlanarParams(
                            offset: 0x082404,
                            width: 8,
                            height: 7,
                            bitplanes: 1,
                            layout: .bitmapFont1Bpl,
                            frameCount: 49,
                            gridColumns: 16,
                            paletteSource: .grayscale
                        ),
                        zoom: 4,
                        showGrid: true
                    ),
                    bookmarkName: "amegas_font_8x7"
                ),
                RipGuideStep(
                    id: "am-7-hunk",
                    stepNumber: 7,
                    title: "Embedded Level Data HUNK",
                    tag: "HUNK",
                    goal: "Locate and carve the embedded AmigaDOS HUNK holding all 20 brick levels.",
                    howToSpot: "Look for big-endian magic '00 00 03 F3' in Detected. RipDeluxe walks the hunk headers automatically to measure the exact 16,152 B span.",
                    trySteps: [
                        "Click Apply Step to jump to 0x0A4CA0 in Hex mode.",
                        "Right-click the 'AmigaDOS HUNK' entry in Detected → Extract File… to save it standalone."
                    ],
                    action: .jumpHex(0x0A4CA0),
                    bookmarkName: "amegas_levels_hunk"
                ),
                RipGuideStep(
                    id: "am-8-audio",
                    stepNumber: 8,
                    title: "Karsten Obarski Looping Track",
                    tag: "Audio",
                    goal: "Play and export the 42,742 B looping music sample at authentic PAL Paula pitch (period 716 → 4,954 Hz).",
                    howToSpot: "The sample bank begins at 0x08449C (SFX #1: 7,000 B, period 358 → 9,908 Hz). The looping tune sits at +50,000 B (0x0907EC).",
                    trySteps: [
                        "Click Apply Step to jump to 0x0907EC with Loop enabled at period 716 PAL.",
                        "Press Space to audition the original hardware pitch, then export .8svx or .wav."
                    ],
                    shortcutHint: "Space Play/Stop · ⌘L Loop",
                    action: .applyAudio(
                        PaulaAudioParams(
                            offset: 0x0907EC,
                            length: 42742,
                            period: 716,
                            clock: .pal,
                            volume: 64,
                            loopEnabled: true
                        )
                    ),
                    bookmarkName: "amegas_obarski_loop"
                )
            ]
        )
    }

    // MARK: - Track 3: General Field Manual

    private static var fieldManualTrack: RipGuideTrack {
        RipGuideTrack(
            id: .fieldManual,
            title: "Field Manual",
            subtitle: "A 5-step playbook for dissecting any unknown ADF, ROM, or Chip-RAM dump.",
            steps: [
                RipGuideStep(
                    id: "fm-1-entropy",
                    stepNumber: 1,
                    title: "Read the Entropy Bands",
                    tag: "Scout",
                    goal: "Triage where graphics, audio, code, and packers live before scrubbing a single byte.",
                    howToSpot: "Gray = empty zeros · Blue = tables/text · Teal = planar bitmaps or 68k code · Orange = 8-bit PCM audio · Pink = crunched/packed data.",
                    trySteps: [
                        "Open any binary and scan the Detected list first for intact FORM, HUNK, or Copper lists.",
                        "If most of the disk is bright pink (entropy > 7.4), look for a packer signature like PP20, CrM!, IMP!, or RNC."
                    ]
                ),
                RipGuideStep(
                    id: "fm-2-align",
                    stepNumber: 2,
                    title: "Lock Planar Alignment",
                    tag: "Planar",
                    goal: "Turn static noise into crisp sprites and screens using fast keyboard scrubbing.",
                    howToSpot: "Vertical diagonal stripes mean wrong width. Interleaved rainbow bands mean wrong Interleaved vs Plane-by-Plane layout or wrong bitplane count.",
                    trySteps: [
                        "Start in Plane-by-Plane or Interleaved at width 320 (screens), 32/64 (tiles/BOBs), or 16 (sprites).",
                        "Press [ and ] to snap width until vertical edges stand straight.",
                        "Cycle 1–6 keys for bitplanes, then fine-tune with ←/→ (byte) and ⇧←/→ (row)."
                    ],
                    shortcutHint: "←/→ Byte · ⇧ Row · ⌥ Frame · [/] Width · 1–6 bpl"
                ),
                RipGuideStep(
                    id: "fm-3-palettes",
                    stepNumber: 3,
                    title: "Find the True Palette",
                    tag: "Palette",
                    goal: "Replace grayscale ramps with the game's original 12-bit OCS $0RGB colors.",
                    howToSpot: "Look for 32- or 64-byte runs where every high nibble is 0 ($0000..$0FFF), Copper COLOR00..31 moves ($0180..$01BE), or an embedded ILBM CMAP.",
                    trySteps: [
                        "Click Scan Nearby in the Palette inspector to rank candidates closest to your current offset.",
                        "Try each top swatch strip until skin tones, skies, and metallic shading snap into place.",
                        "If each tile changes color per frame, switch to Inline (+offset) right after the bitmap."
                    ]
                ),
                RipGuideStep(
                    id: "fm-4-audio",
                    stepNumber: 4,
                    title: "Hunt Raw Paula PCM Audio",
                    tag: "Audio",
                    goal: "Identify and audition headerless 8-bit signed SFX and music loops.",
                    howToSpot: "Jump to orange entropy bands, switch to Audio mode, and look for centered waveforms with smooth zero-crossings.",
                    trySteps: [
                        "Try common Amiga Paula periods first: 250 (14.2 kHz), 298 (11.9 kHz), 358 (9.9 kHz), 500 (7.1 kHz), 716 (4.95 kHz).",
                        "Enable Loop (⌘L) and click inside the waveform to test loop start offsets.",
                        "Export to IFF 8SVX for Amiga tools or WAV for modern DAWs."
                    ],
                    shortcutHint: "Space Play/Stop · ⌘L Loop"
                ),
                RipGuideStep(
                    id: "fm-5-recipes",
                    stepNumber: 5,
                    title: "Save Recipes & Use MCP",
                    tag: "Workflow",
                    goal: "Turn discoveries into repeatable extraction manifests instead of throwaway scripts.",
                    howToSpot: "Every view you dial in can be saved as a bookmark and exported as a .ripdeluxe.json recipe.",
                    trySteps: [
                        "Press ⌘B on each asset you lock in, then File → Save Recipe….",
                        "Open Settings (⌘,) to copy the ready-to-run MCP command for Codex, Claude, Cursor, or Antigravity.",
                        "AI agents can call render_planar and visually inspect returned PNGs directly."
                    ],
                    shortcutHint: "⌘B Bookmark · ⌘, MCP Setup"
                )
            ]
        )
    }
}

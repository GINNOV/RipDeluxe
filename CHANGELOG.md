# Changelog

## 1.1.0 (Build 2) — 2026-12-31

### Added
- **Interactive Guides Side Rail (`⇧⌘G`):** Collapsible trailing rail with track picker, numbered step pills, completion tracking, **Apply Step**, **Bookmark**, and **Previous / Next** navigation.
- **Built-In Practice Disk (`PracticeDiskGenerator`):** Zero-file, copyright-free synthetic binary (`RipDeluxe_Practice.bin`) with an embedded ByteRun1 `FORM ILBM`, Copper `COLOR00..15` list, 4 sequential `32×32` 4-bpl tiles with inline `$0RGB` palettes, 4 `32×16` BOB+mask frames, 8 rotating `16×16` 2-bpl hardware sprites, 16 `8×7` 1-bpl font glyphs, an embedded AmigaDOS `HUNK`, a Paula SFX, and a looping C-major arpeggio.
- **Amegas (1987) Dissection Track (8 steps):** Exact one-click presets for the dual PAL/NTSC 880 KB ADF (Stage 1 splash, PAL screen, 12 bg tiles, 41 paddle BOBs, 54 hardware sprites, `8×7` font, embedded level `HUNK`, and Karsten Obarski's looping track at period `716` PAL). Auto-selects when an Amegas ADF is opened.
- **Field Manual Track (5 steps):** Concise playbook for triaging entropy bands, locking planar alignment, hunting palettes, auditioning raw Paula PCM, and saving `.ripdeluxe.json` recipes.

### Fixed
- **Styled DMG Background:** Switched `gendmg.sh` to `dmgbuild` so `.DS_Store` binds the `BACK TO THE AMIGA` background and icon layout reliably without Finder AppleEvents.

## 1.0.0 (Build 1) — 2026-12-31

### Added
- **Native macOS 15.0 Workbench (`RipDeluxe`):** Dark-mode 3-pane SwiftUI interface with interactive entropy minimap, carved hits & bookmarks sidebar, nearest-neighbor zoomable planar canvas, synchronized hex/ASCII peek bar, and keyboard scrubbing (`←`/`→`, `⇧←`/`⇧→`, `⌥←`/`⌥→`, `[`/`]`, `1`–`6`, `⌘+`/`⌘-`/`⌘0`).
- **6 Planar Graphics Layouts (`RipDeluxeCore`):** Interleaved, plane-by-plane (sequential), BOB + blitter mask, 2-bpl hardware sprites, 4-bpl attached sprites, and 1-bpl bitmap fonts — with modulo/stride, multi-frame sprite sheets, and inline per-record `$0RGB` palettes.
- **Entropy Heatmap & Auto-Carver:** Shannon entropy profiling plus signature scanning for `FORM` (`ILBM`, `PBM`, `8SVX`), AmigaDOS `HUNK` (`000003f3`), ProTracker/OctaMED modules, Copper `COLORxx` lists, and Amiga packers (`PP20`, `CrM!`, `IMP!`, `ATN!`, `Ice!`, `RNC`, `S404`, `TPWM`, `XPKF`).
- **Raw Paula Audio Scout:** Interactive 8-bit signed PCM waveform scrubber with loop handles, PAL (`3546895 / period`) & NTSC (`3579545 / period`) clock auditioning, live `AVAudioEngine` playback, and `.8svx` / `.wav` export.
- **Cross-Suite Handoff & Exporters:** Pure-Swift IFF ILBM writer (raw & ByteRun1, `masking=1`, `CAMG`), IFF 8SVX writer, WAV exporter, reproducible `.ripdeluxe.json` recipes, **Edit in PixDeluxe**, and **Open in AuDeluxe** (with `.8svx`/`.wav` fallback).
- **Headless Stdio MCP Server (`--mcp-server`):** Zero-dependency JSON-RPC 2.0 server exposing 7 tools (`inspect_binary`, `scan_entropy_and_signatures`, `find_palettes`, `render_planar`, `extract_container`, `export_audio`, `apply_recipe`) with inline base64 PNG previews.
- **Sparkle 2 Auto-Updates:** Integrated EdDSA-signed update checking via `appcast.xml` and universal (`arm64` + `x86_64`) DMG packaging.

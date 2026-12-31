# Changelog

## 1.0.0 (Build 1) — 2026-12-31

### Added
- **Native macOS 15.0 Workbench (`RipDeluxe`):** Dark-mode 3-pane SwiftUI interface with interactive entropy minimap, carved hits & bookmarks sidebar, nearest-neighbor zoomable planar canvas, synchronized hex/ASCII peek bar, and keyboard scrubbing (`←`/`→`, `⇧←`/`⇧→`, `⌥←`/`⌥→`, `[`/`]`, `1`–`6`, `⌘+`/`⌘-`/`⌘0`).
- **6 Planar Graphics Layouts (`RipDeluxeCore`):** Interleaved, plane-by-plane (sequential), BOB + blitter mask, 2-bpl hardware sprites, 4-bpl attached sprites, and 1-bpl bitmap fonts — with modulo/stride, multi-frame sprite sheets, and inline per-record `$0RGB` palettes.
- **Entropy Heatmap & Auto-Carver:** Shannon entropy profiling plus signature scanning for `FORM` (`ILBM`, `PBM`, `8SVX`), AmigaDOS `HUNK` (`000003f3`), ProTracker/OctaMED modules, Copper `COLORxx` lists, and Amiga packers (`PP20`, `CrM!`, `IMP!`, `ATN!`, `Ice!`, `RNC`, `S404`, `TPWM`, `XPKF`).
- **Raw Paula Audio Scout:** Interactive 8-bit signed PCM waveform scrubber with loop handles, PAL (`3546895 / period`) & NTSC (`3579545 / period`) clock auditioning, live `AVAudioEngine` playback, and `.8svx` / `.wav` export.
- **Cross-Suite Handoff & Exporters:** Pure-Swift IFF ILBM writer (raw & ByteRun1, `masking=1`, `CAMG`), IFF 8SVX writer, WAV exporter, reproducible `.ripdeluxe.json` recipes, **Edit in PixDeluxe**, and **Open in AuDeluxe** (with `.8svx`/`.wav` fallback).
- **Headless Stdio MCP Server (`--mcp-server`):** Zero-dependency JSON-RPC 2.0 server exposing 7 tools (`inspect_binary`, `scan_entropy_and_signatures`, `find_palettes`, `render_planar`, `extract_container`, `export_audio`, `apply_recipe`) with inline base64 PNG previews.
- **Sparkle 2 Auto-Updates:** Integrated EdDSA-signed update checking via `appcast.xml` and universal (`arm64` + `x86_64`) DMG packaging.

# RipDeluxe

Native macOS raw Amiga asset ripper — interactive planar graphics & sprite canvas, Copper/`$0RGB` palette scanner, entropy heatmap & container carver, raw Paula 8-bit PCM audio scout, one-click handoff to **PixDeluxe** & **AuDeluxe**, reproducible `.ripdeluxe.json` recipes, and a built-in headless stdio MCP server (`--mcp-server`) for AI agents.

[![Download Latest Release](https://img.shields.io/github/v/release/GINNOV/RipDeluxe?label=Download%20Latest%20Release&style=for-the-badge&color=2ea043)](https://github.com/GINNOV/RipDeluxe/releases/latest) [![Changelog](https://img.shields.io/badge/Changelog-What's%20New-0969da?style=for-the-badge)](CHANGELOG.md) [![ginnov.github.io](https://img.shields.io/badge/Website-ginnov.github.io-6e40c9?style=for-the-badge)](https://ginnov.github.io)

![RipDeluxe main window](docs/screenshot.png)

## Install

Requires **macOS 15 or later**. Download the latest universal (Apple silicon & Intel) DMG from [Releases](https://github.com/GINNOV/RipDeluxe/releases/latest) and drag **RipDeluxe.app** into **Applications**.

Because the app is not notarized with Apple, macOS may block the first launch — remove quarantine with `xattr -rc "/Applications/RipDeluxe.app"` or drag it onto [Sentinel](https://github.com/alienator88/Sentinel) (**Unquarantine** only, not self-sign). Once installed, updates are built in via **RipDeluxe → Check for Updates…**.

## Capabilities

- **Inputs:** `.adf` (DD 880 KB / HD 1.76 MB, DOS & NDOS trackloader detection), Kickstart `.rom`, raw `.bin`, and memory dumps.
- **Visual Planar Canvas:** Real-time scrubbing for interleaved, plane-by-plane (sequential), BOB + blitter mask, 2-bpl hardware sprites, 4-bpl attached sprites, and 1-bpl bitmap fonts — with modulo/stride, multi-frame sprite sheets, inline per-record `$0RGB` palettes, and keyboard shortcuts (`←`/`→`, `⇧←`/`⇧→`, `⌥←`/`⌥→`, `[`/`]`, `1`–`6`, `⌘+`/`⌘-`/`⌘0`).
- **Entropy Heatmap & Auto-Carver:** Shannon entropy minimap plus signature scanning for `FORM` (`ILBM`, `PBM`, `8SVX`), AmigaDOS `HUNK` (`000003f3`), ProTracker/OctaMED modules, Copper `COLORxx` lists, and Amiga packers (`PP20`, `CrM!`, `IMP!`, `ATN!`, `Ice!`, `RNC`, `S404`, `TPWM`, `XPKF`).
- **Paula Audio Scout:** 8-bit signed PCM waveform viewer with loop-region handles, PAL (`3546895 / period`) and NTSC (`3579545 / period`) period auditioning, live `AVAudioEngine` playback, and export to `.8svx` / `.wav`.
- **Cross-Suite Handoff & Recipes:** Emit clean IFF ILBM directly into **PixDeluxe** (`⌘E`), send `.8svx` samples to **AuDeluxe** (with `.8svx`/`.wav` export fallback), and save/re-run `.ripdeluxe.json` extraction recipes.

## Headless MCP Server

Connect Claude Desktop, Cursor, Codex, or Antigravity directly without opening a window:

```bash
codex mcp add rip-deluxe -- "/Applications/RipDeluxe.app/Contents/MacOS/RipDeluxe" --mcp-server
```

Tools exposed: `inspect_binary`, `scan_entropy_and_signatures`, `find_palettes`, `render_planar`, `extract_container`, `export_audio`, `apply_recipe`.

## Want to build or tweak the code yourself?

Give this to your coding agent to get RipDeluxe built and running locally:

```text
Clone https://github.com/GINNOV/RipDeluxe, run `swift test`, generate RipDeluxe.xcodeproj with `xcodegen generate`, and build/run RipDeluxe on macOS 15+ (the local RipDeluxeCore package and Sparkle resolve automatically). Let me know when it's ready to edit.
```

## More in the Amiga Suite

Part of the open-source Amiga tools collection at [ginnov.github.io](https://ginnov.github.io):

| Project | What it does |
| --- | --- |
| [ADFinder](https://github.com/GINNOV/ADFinder) | Finder-style macOS manager for ADF/HDF disks — X-Copy Pro, NDOS trackloaders, DD/HD & RDB partitions, Bootblock Manager & Edit in PixDeluxe |
| [AmigaROMExplorer](https://github.com/GINNOV/AmigaROMExplorer) | macOS Kickstart ROM workbench, custom ROM builder, visual KS 1.3 boot screen editor, split-chip/EPROM prep, Quick Look & MCP server |
| [AuDeluxe](https://github.com/GINNOV/AuDeluxe) | macOS tracker player with ProTracker 2.3D view & Paula scope, IFF 8SVX, ADF audio extractor, WAV export & playable Quick Look |
| [PixDeluxe](https://github.com/GINNOV/PixDeluxe) | macOS Amiga pixel-art editor, IFF/ILBM/PBM viewer, folder browser, batch PNG/JPEG converter & built-in Finder Quick Look |
| [IFFViewer](https://github.com/GINNOV/IFFViewer) | Standalone macOS Finder thumbnails & Spacebar Quick Look previews for Amiga IFF images |
| [AmigaPlayground](https://github.com/GINNOV/AmigaPlayground) | Native macOS 68k assembly IDE with local Apple Silicon MLX AI, `vasm`, ADF export & emulator integration |
| [AmigaLoginScreen](https://github.com/GINNOV/AmigaLoginScreen) | Universal macOS droplet & CLI for classic Kickstart boot screens or pixel art on desktop & macOS 14+ lock screen |
| [send2adf](https://github.com/GINNOV/send2adf) | Lightweight C CLI to package files & folders into bootable 880 KB Amiga ADF disk images |
| [swiftlibIFF](https://github.com/GINNOV/swiftlibIFF) | Memory-safe zero-dependency Swift Package (`CSafeIFF` + `SwiftLibIFF`) for decoding Amiga IFF/ILBM/PBM images |
| [aMiLa](https://github.com/GINNOV/aMiLa) | Amiga 68k AI fine-tuning pipeline, MLX runtime, verified ASM/C dataset corpus & vAmigaWeb MCP server |
| [amiga-tutorials](https://github.com/GINNOV/amiga-tutorials) | Commodore Amiga 68k assembly tutorials, *Total Amiga Assembler* archive & NDK 3.9 starter project |

## Links & License

- [Details & screenshots](https://ginnov.github.io/littlethings/amiga/ripdeluxe_learnmore.html) · [CHANGELOG.md](CHANGELOG.md) · [Releases](https://github.com/GINNOV/RipDeluxe/releases/latest) · [LICENSE](LICENSE) (MIT — RipDeluxe never distributes copyrighted game disks or ROM images)

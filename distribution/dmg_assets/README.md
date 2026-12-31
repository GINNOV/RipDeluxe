# RipDeluxe

Rip raw planar graphics, hardware sprites, BOBs with blitter masks, bitmap fonts, Copper/`$0RGB` palettes, embedded containers, and Paula 8-bit signed PCM audio straight out of Amiga `.adf` floppies, Kickstart ROMs, and raw binaries — bridging bare-metal games directly into **PixDeluxe** and **AuDeluxe**.

## Install

1. Drag **RipDeluxe.app** to **Applications**.
2. Open the app once to launch the workbench and enable built-in Sparkle updates (**RipDeluxe → Check for Updates…**).
3. Drag and drop any `.adf`, `.rom`, `.bin`, or raw RAM dump into the window.

## Quarantine flag

Unsigned builds may be blocked by Gatekeeper. Remove the quarantine attribute:

```bash
xattr -rc /Applications/RipDeluxe.app
```

Or use [Sentinel](https://github.com/alienator88/Sentinel) to unquarantine visually (do not self-sign).

## Headless MCP Server

Connect AI coding agents directly without opening a window:

```bash
codex mcp add rip-deluxe -- "/Applications/RipDeluxe.app/Contents/MacOS/RipDeluxe" --mcp-server
```

RipDeluxe never distributes copyrighted game disks or ROM images.

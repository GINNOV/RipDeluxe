import Foundation

public enum PlanarDecoder {
    public static func rowBytes(width: Int, layout: PlanarLayout) -> Int {
        switch layout {
        case .hardwareSprite2Bpl, .attachedSprite4Bpl:
            return 2 // Hardware sprites are always 16 px wide (1 word per plane row)
        case .bitmapFont1Bpl:
            return max(1, (width + 7) / 8)
        case .interleaved, .sequential, .bobWithMask:
            return max(2, ((width + 15) / 16) * 2)
        }
    }

    public static func singleFrameByteSize(params: PlanarParams) -> Int {
        let w = params.layout.isFixedSpriteWidth ? 16 : max(1, params.width)
        let h = max(1, params.height)
        let bpl = params.layout.effectiveBitplanes(requested: params.bitplanes)
        let rBytes = rowBytes(width: w, layout: params.layout)
        let mod = max(0, params.modulo)
        let ctrlBytes = (params.layout.isFixedSpriteWidth && params.skipSpriteControlWords) ? 4 : 0

        switch params.layout {
        case .interleaved:
            return h * (bpl * (rBytes + mod))
        case .sequential:
            return bpl * h * (rBytes + mod)
        case .bobWithMask:
            return (bpl + 1) * h * (rBytes + mod)
        case .hardwareSprite2Bpl:
            return ctrlBytes + h * (4 + mod) + (ctrlBytes > 0 ? 4 : 0)
        case .attachedSprite4Bpl:
            let oneSprite = ctrlBytes + h * (4 + mod) + (ctrlBytes > 0 ? 4 : 0)
            return oneSprite * 2
        case .bitmapFont1Bpl:
            return h * (rBytes + mod)
        }
    }

    public static func decode(source: BinarySource, params: PlanarParams) -> DecodedPlanarResult {
        let layout = params.layout
        let cellW = layout.isFixedSpriteWidth ? 16 : max(1, min(2048, params.width))
        let cellH = max(1, min(2048, params.height))
        let bpl = layout.effectiveBitplanes(requested: params.bitplanes)
        let numColors = 1 << bpl
        let rBytes = rowBytes(width: cellW, layout: layout)
        let mod = max(0, params.modulo)
        let frames = max(1, min(1024, params.frameCount))
        let cols = max(1, min(frames, params.gridColumns))
        let rows = (frames + cols - 1) / cols

        let autoFrameBytes = singleFrameByteSize(params: PlanarParams(
            offset: params.offset,
            width: cellW,
            height: cellH,
            bitplanes: bpl,
            layout: layout,
            modulo: mod,
            skipSpriteControlWords: params.skipSpriteControlWords
        ))
        let stride = params.recordStride > 0 ? params.recordStride : autoFrameBytes

        let sheetW = cols * cellW
        let sheetH = rows * cellH
        let totalPixels = sheetW * sheetH

        var indexed = [UInt8](repeating: 0, count: totalPixels)
        var maskBuffer: [UInt8]? = (layout == .bobWithMask) ? [UInt8](repeating: 0, count: totalPixels) : nil
        var rgba = [UInt8](repeating: 0, count: totalPixels * 4)

        let basePalette = resolvePalette(source: source, paletteSource: params.paletteSource, recordOffset: params.offset, numColors: numColors)
        let bg = basePalette.first ?? RGBColor(r: 0, g: 0, b: 0)
        for idx in 0..<totalPixels {
            let rOff = idx * 4
            rgba[rOff] = bg.r
            rgba[rOff + 1] = bg.g
            rgba[rOff + 2] = bg.b
            rgba[rOff + 3] = 255
        }

        let startOffset = max(0, params.offset)
        var maxEndOffset = startOffset

        for frameIndex in 0..<frames {
            let recOffset = startOffset + frameIndex * stride
            if recOffset >= source.count { break }

            let cellX = (frameIndex % cols) * cellW
            let cellY = (frameIndex / cols) * cellH

            let framePalette: [RGBColor]
            if case .inlinePerRecord(let rel, let count) = params.paletteSource {
                framePalette = readOCS12BitPalette(source: source, offset: recOffset + rel, count: count, targetCount: numColors)
            } else {
                framePalette = basePalette
            }

            decodeSingleFrame(
                source: source,
                recordOffset: recOffset,
                width: cellW,
                height: cellH,
                bitplanes: bpl,
                layout: layout,
                rowBytes: rBytes,
                modulo: mod,
                skipSpriteControlWords: params.skipSpriteControlWords,
                sheetWidth: sheetW,
                destX: cellX,
                destY: cellY,
                indexed: &indexed,
                mask: &maskBuffer,
                palette: framePalette,
                showMaskOverlay: params.showMaskOverlay,
                rgba: &rgba
            )

            maxEndOffset = max(maxEndOffset, min(source.count, recOffset + stride))
        }

        return DecodedPlanarResult(
            width: sheetW,
            height: sheetH,
            bitplanes: bpl,
            indexedPixels: indexed,
            maskPixels: maskBuffer,
            rgbaBytes: rgba,
            palette: basePalette,
            bytesConsumed: max(0, maxEndOffset - startOffset),
            singleFrameBytes: stride,
            frameCount: frames,
            gridColumns: cols,
            cellWidth: cellW,
            cellHeight: cellH
        )
    }

    private static func decodeSingleFrame(
        source: BinarySource,
        recordOffset: Int,
        width: Int,
        height: Int,
        bitplanes: Int,
        layout: PlanarLayout,
        rowBytes: Int,
        modulo: Int,
        skipSpriteControlWords: Bool,
        sheetWidth: Int,
        destX: Int,
        destY: Int,
        indexed: inout [UInt8],
        mask: inout [UInt8]?,
        palette: [RGBColor],
        showMaskOverlay: Bool,
        rgba: inout [UInt8]
    ) {
        let rowStep = rowBytes + modulo
        let data = source.data
        let dataCount = data.count
        let baseIdx = data.startIndex

        let palCount = palette.count

        @inline(__always)
        func writePixel(localX: Int, localY: Int, colorIndex: UInt8, maskBit: UInt8?) {
            let dstIdx = (destY + localY) * sheetWidth + (destX + localX)
            indexed[dstIdx] = colorIndex
            if maskBit != nil {
                mask?[dstIdx] = maskBit!
            }
            let c = palette[Int(colorIndex) < palCount ? Int(colorIndex) : 0]
            let rOff = dstIdx * 4
            if showMaskOverlay, let m = maskBit, m == 0 {
                // Dim masked-out background pixels with subtle magenta tint
                rgba[rOff] = UInt8((Int(c.r) + 120) / 3)
                rgba[rOff + 1] = UInt8(Int(c.g) / 3)
                rgba[rOff + 2] = UInt8((Int(c.b) + 120) / 3)
                rgba[rOff + 3] = 255
            } else {
                rgba[rOff] = c.r
                rgba[rOff + 1] = c.g
                rgba[rOff + 2] = c.b
                rgba[rOff + 3] = 255
            }
        }

        switch layout {
        case .interleaved:
            for y in 0..<height {
                for x in 0..<width {
                    var color: UInt8 = 0
                    let byteInRow = x >> 3
                    let bitMask = UInt8(0x80 >> (x & 7))
                    for p in 0..<bitplanes {
                        let off = recordOffset + (y * bitplanes + p) * rowStep + byteInRow
                        if off >= 0 && off < dataCount && (data[baseIdx + off] & bitMask) != 0 {
                            color |= UInt8(1 << p)
                        }
                    }
                    writePixel(localX: x, localY: y, colorIndex: color, maskBit: nil)
                }
            }

        case .sequential, .bitmapFont1Bpl:
            let planeSize = height * rowStep
            for y in 0..<height {
                for x in 0..<width {
                    var color: UInt8 = 0
                    let byteInRow = x >> 3
                    let bitMask = UInt8(0x80 >> (x & 7))
                    for p in 0..<bitplanes {
                        let off = recordOffset + p * planeSize + y * rowStep + byteInRow
                        if off >= 0 && off < dataCount && (data[baseIdx + off] & bitMask) != 0 {
                            color |= UInt8(1 << p)
                        }
                    }
                    writePixel(localX: x, localY: y, colorIndex: color, maskBit: nil)
                }
            }

        case .bobWithMask:
            let planeSize = height * rowStep
            let maskPlaneOff = bitplanes * planeSize
            for y in 0..<height {
                for x in 0..<width {
                    var color: UInt8 = 0
                    let byteInRow = x >> 3
                    let bitMask = UInt8(0x80 >> (x & 7))
                    for p in 0..<bitplanes {
                        let off = recordOffset + p * planeSize + y * rowStep + byteInRow
                        if off >= 0 && off < dataCount && (data[baseIdx + off] & bitMask) != 0 {
                            color |= UInt8(1 << p)
                        }
                    }
                    let mOff = recordOffset + maskPlaneOff + y * rowStep + byteInRow
                    let mBit: UInt8 = (mOff >= 0 && mOff < dataCount && (data[baseIdx + mOff] & bitMask) != 0) ? 1 : 0
                    writePixel(localX: x, localY: y, colorIndex: color, maskBit: mBit)
                }
            }

        case .hardwareSprite2Bpl:
            let ctrl = skipSpriteControlWords ? 4 : 0
            let lineStep = 4 + modulo
            for y in 0..<height {
                let rowOff = recordOffset + ctrl + y * lineStep
                let w0 = source.readUInt16BE(at: rowOff) ?? 0
                let w1 = source.readUInt16BE(at: rowOff + 2) ?? 0
                for x in 0..<16 {
                    let shift = 15 - x
                    let color = UInt8(((w0 >> shift) & 1) | (((w1 >> shift) & 1) << 1))
                    writePixel(localX: x, localY: y, colorIndex: color, maskBit: nil)
                }
            }

        case .attachedSprite4Bpl:
            let ctrl = skipSpriteControlWords ? 4 : 0
            let lineStep = 4 + modulo
            let sprSize = ctrl + height * lineStep + ctrl
            let secondStart = recordOffset + sprSize
            for y in 0..<height {
                let r0 = recordOffset + ctrl + y * lineStep
                let r1 = secondStart + ctrl + y * lineStep
                let w0 = source.readUInt16BE(at: r0) ?? 0
                let w1 = source.readUInt16BE(at: r0 + 2) ?? 0
                let w2 = source.readUInt16BE(at: r1) ?? 0
                let w3 = source.readUInt16BE(at: r1 + 2) ?? 0
                for x in 0..<16 {
                    let shift = 15 - x
                    let color = UInt8(
                        ((w0 >> shift) & 1)
                        | (((w1 >> shift) & 1) << 1)
                        | (((w2 >> shift) & 1) << 2)
                        | (((w3 >> shift) & 1) << 3)
                    )
                    writePixel(localX: x, localY: y, colorIndex: color, maskBit: nil)
                }
            }
        }
    }

    public static func resolvePalette(
        source: BinarySource,
        paletteSource: PaletteSource,
        recordOffset: Int,
        numColors: Int
    ) -> [RGBColor] {
        switch paletteSource {
        case .grayscale:
            return RGBColor.grayscale(count: numColors)
        case .workbenchPreset:
            return normalizePalette(RGBColor.workbenchPreset, count: numColors)
        case .fixed(let colors):
            return normalizePalette(colors, count: numColors)
        case .offset(let off, let count):
            return readOCS12BitPalette(source: source, offset: off, count: count, targetCount: numColors)
        case .inlinePerRecord(let rel, let count):
            return readOCS12BitPalette(source: source, offset: recordOffset + rel, count: count, targetCount: numColors)
        }
    }

    public static func readOCS12BitPalette(
        source: BinarySource,
        offset: Int,
        count: Int,
        targetCount: Int
    ) -> [RGBColor] {
        let clampedCount = max(1, min(64, count))
        var colors: [RGBColor] = []
        colors.reserveCapacity(clampedCount)
        for i in 0..<clampedCount {
            if let word = source.readUInt16BE(at: offset + i * 2) {
                colors.append(RGBColor(amiga12Bit: word))
            } else {
                colors.append(RGBColor(r: 0, g: 0, b: 0))
            }
        }
        return normalizePalette(colors, count: targetCount)
    }

    public static func normalizePalette(_ palette: [RGBColor], count: Int) -> [RGBColor] {
        let target = max(2, count)
        if palette.isEmpty {
            return RGBColor.grayscale(count: target)
        }
        if palette.count >= target {
            return Array(palette.prefix(target))
        }
        return palette + Array(repeating: RGBColor(r: 0, g: 0, b: 0), count: target - palette.count)
    }
}

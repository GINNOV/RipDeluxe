import Foundation

public enum IFFReader {
    /// Decodes a standard Amiga IFF `FORM ILBM` (uncompressed or ByteRun1, optional mask plane)
    /// into a `DecodedPlanarResult` suitable for direct preview and re-export.
    public static func decodeILBM(data: Data) -> DecodedPlanarResult? {
        guard data.count >= 12 else { return nil }
        let base = data.startIndex
        guard asciiTag(data, offset: 0) == "FORM",
              let formLen = readUInt32BE(data, offset: 4),
              asciiTag(data, offset: 8) == "ILBM" else {
            return nil
        }

        let formEnd = min(data.count, 8 + Int(formLen))
        var cursor = 12
        var width = 0
        var height = 0
        var nPlanes = 0
        var masking: UInt8 = 0
        var compression: UInt8 = 0
        var palette: [RGBColor] = []
        var bodyData: Data?
        var hasBMHD = false
        var steps = 0

        while cursor + 8 <= formEnd && steps < 128 {
            steps += 1
            guard let tag = asciiTag(data, offset: cursor),
                  let size = readUInt32BE(data, offset: cursor + 4) else {
                break
            }
            let payloadStart = cursor + 8
            let payloadLen = Int(size)
            guard payloadStart + payloadLen <= formEnd else { break }

            if tag == "BMHD", payloadLen >= 11,
               let w = readUInt16BE(data, offset: payloadStart),
               let h = readUInt16BE(data, offset: payloadStart + 2) {
                width = Int(w)
                height = Int(h)
                nPlanes = Int(data[base + payloadStart + 8])
                masking = data[base + payloadStart + 9]
                compression = data[base + payloadStart + 10]
                hasBMHD = true
            } else if tag == "CMAP", payloadLen >= 3 {
                let count = payloadLen / 3
                var colors: [RGBColor] = []
                colors.reserveCapacity(count)
                for i in 0..<count {
                    let p = base + payloadStart + i * 3
                    colors.append(RGBColor(r: data[p], g: data[p + 1], b: data[p + 2]))
                }
                palette = colors
            } else if tag == "BODY" {
                bodyData = data[(base + payloadStart)..<(base + payloadStart + payloadLen)]
            }

            cursor = payloadStart + payloadLen + (payloadLen & 1)
        }

        guard hasBMHD,
              width > 0, height > 0,
              width <= 4096, height <= 4096,
              (1...8).contains(nPlanes),
              let bodyData else {
            return nil
        }

        let rowBytes = ((width + 15) / 16) * 2
        let hasMaskPlane = (masking == 1)
        let planesPerRow = nPlanes + (hasMaskPlane ? 1 : 0)
        let expected = height * planesPerRow * rowBytes

        let raw: [UInt8]
        if compression == 1 {
            raw = unpackByteRun1(bodyData, expectedCount: expected)
        } else if compression == 0 {
            raw = Array(bodyData.prefix(expected))
        } else {
            return nil
        }

        let numColors = 1 << nPlanes
        let normPalette = PlanarDecoder.normalizePalette(palette, count: numColors)
        let totalPixels = width * height
        var indexed = [UInt8](repeating: 0, count: totalPixels)
        var mask: [UInt8]? = hasMaskPlane ? [UInt8](repeating: 0, count: totalPixels) : nil
        var rgba = [UInt8](repeating: 0, count: totalPixels * 4)

        var idx = 0
        for y in 0..<height {
            let rowStart = y * width
            for pl in 0..<planesPerRow {
                let isMask = (pl >= nPlanes)
                let bit = UInt8(1 << pl)
                for x in 0..<width {
                    let byteOff = idx + (x >> 3)
                    guard byteOff < raw.count else { break }
                    if (raw[byteOff] & UInt8(0x80 >> (x & 7))) != 0 {
                        if isMask {
                            mask?[rowStart + x] = 1
                        } else {
                            indexed[rowStart + x] |= bit
                        }
                    }
                }
                idx += rowBytes
            }
        }

        let palCount = normPalette.count
        for p in 0..<totalPixels {
            let cIdx = Int(indexed[p])
            let c = normPalette[cIdx < palCount ? cIdx : 0]
            let rOff = p * 4
            rgba[rOff] = c.r
            rgba[rOff + 1] = c.g
            rgba[rOff + 2] = c.b
            rgba[rOff + 3] = 255
        }

        return DecodedPlanarResult(
            width: width,
            height: height,
            bitplanes: nPlanes,
            indexedPixels: indexed,
            maskPixels: mask,
            rgbaBytes: rgba,
            palette: normPalette,
            bytesConsumed: formEnd,
            singleFrameBytes: formEnd,
            frameCount: 1,
            gridColumns: 1,
            cellWidth: width,
            cellHeight: height
        )
    }

    private static func unpackByteRun1(_ data: Data, expectedCount: Int) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(expectedCount)
        let bytes = Array(data)
        var i = 0
        let n = bytes.count
        while i < n && out.count < expectedCount {
            let b = bytes[i]
            i += 1
            if b < 128 {
                let count = Int(b) + 1
                let end = min(n, i + count)
                let remaining = expectedCount - out.count
                let sliceEnd = min(end, i + remaining)
                out.append(contentsOf: bytes[i..<sliceEnd])
                i += count
            } else if b > 128 {
                let count = min(257 - Int(b), expectedCount - out.count)
                guard i < n else { break }
                out.append(contentsOf: repeatElement(bytes[i], count: count))
                i += 1
            }
            // b == 128 is a no-op
        }
        return out
    }

    private static func asciiTag(_ data: Data, offset: Int) -> String? {
        guard offset >= 0, offset + 4 <= data.count else { return nil }
        let base = data.startIndex + offset
        return String(bytes: data[base..<(base + 4)], encoding: .ascii)
    }

    private static func readUInt16BE(_ data: Data, offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= data.count else { return nil }
        let base = data.startIndex + offset
        return (UInt16(data[base]) << 8) | UInt16(data[base + 1])
    }

    private static func readUInt32BE(_ data: Data, offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= data.count else { return nil }
        let base = data.startIndex + offset
        return (UInt32(data[base]) << 24)
            | (UInt32(data[base + 1]) << 16)
            | (UInt32(data[base + 2]) << 8)
            | UInt32(data[base + 3])
    }
}

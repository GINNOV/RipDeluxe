import Foundation

public enum IFFCompression: UInt8, Codable, Sendable {
    case none = 0
    case byteRun1 = 1
}

public enum IFFWriterError: LocalizedError, Sendable {
    case invalidDimensions(width: Int, height: Int)
    case invalidBitplanes(Int)
    case pixelCountMismatch(expected: Int, actual: Int)

    public var errorDescription: String? {
        switch self {
        case .invalidDimensions(let w, let h):
            return "Invalid IFF dimensions \(w)×\(h)."
        case .invalidBitplanes(let bpl):
            return "Bitplane count \(bpl) must be between 1 and 8."
        case .pixelCountMismatch(let expected, let actual):
            return "Expected \(expected) indexed pixels, received \(actual)."
        }
    }
}

public enum IFFWriter {
    public static func encodeILBM(
        width: Int,
        height: Int,
        nPlanes: Int,
        palette: [RGBColor],
        indexedPixels: [UInt8],
        maskPixels: [UInt8]? = nil,
        transparentColor: UInt16 = 0,
        compression: IFFCompression = .none,
        viewMode: UInt32? = nil,
        xAspect: UInt8 = 10,
        yAspect: UInt8 = 11
    ) throws -> Data {
        guard width > 0, height > 0, width <= Int(UInt16.max), height <= Int(UInt16.max) else {
            throw IFFWriterError.invalidDimensions(width: width, height: height)
        }
        guard (1...8).contains(nPlanes) else {
            throw IFFWriterError.invalidBitplanes(nPlanes)
        }
        let expected = width * height
        guard indexedPixels.count == expected else {
            throw IFFWriterError.pixelCountMismatch(expected: expected, actual: indexedPixels.count)
        }

        let includeMaskPlane = (maskPixels != nil && maskPixels?.count == expected)
        let masking: UInt8 = includeMaskPlane ? 1 : (transparentColor > 0 ? 2 : 0)

        let rowBytes = ((width + 15) / 16) * 2
        let pageW = UInt16(min(max(width, 320), Int(UInt16.max)))
        let pageH = UInt16(min(max(height, 256), Int(UInt16.max)))

        // BMHD (20 bytes)
        var bmhd = Data()
        appendUInt16BE(&bmhd, UInt16(width))
        appendUInt16BE(&bmhd, UInt16(height))
        appendUInt16BE(&bmhd, 0) // x origin
        appendUInt16BE(&bmhd, 0) // y origin
        bmhd.append(UInt8(nPlanes))
        bmhd.append(masking)
        bmhd.append(compression.rawValue)
        bmhd.append(0) // pad
        appendUInt16BE(&bmhd, transparentColor)
        bmhd.append(xAspect)
        bmhd.append(yAspect)
        appendUInt16BE(&bmhd, pageW)
        appendUInt16BE(&bmhd, pageH)

        // CMAP
        let cmapEntries = 1 << nPlanes
        let normPal = PlanarDecoder.normalizePalette(palette, count: cmapEntries)
        var cmap = Data()
        cmap.reserveCapacity(cmapEntries * 3)
        for c in normPal {
            cmap.append(c.r)
            cmap.append(c.g)
            cmap.append(c.b)
        }

        var chunks: [Data] = [
            makeChunk(tag: "BMHD", payload: bmhd),
            makeChunk(tag: "CMAP", payload: cmap)
        ]

        if let viewMode {
            var camg = Data()
            appendUInt32BE(&camg, viewMode)
            chunks.append(makeChunk(tag: "CAMG", payload: camg))
        }

        // BODY (interleaved row-by-row planar, optional 1-bpl mask plane appended per row)
        var rawBody = Data()
        let totalPlanesPerRow = nPlanes + (includeMaskPlane ? 1 : 0)
        rawBody.reserveCapacity(height * totalPlanesPerRow * rowBytes)

        var planeRow = [UInt8](repeating: 0, count: rowBytes)
        for y in 0..<height {
            let rowStart = y * width
            for p in 0..<nPlanes {
                for i in 0..<rowBytes { planeRow[i] = 0 }
                let bit = UInt8(1 << p)
                for x in 0..<width {
                    if (indexedPixels[rowStart + x] & bit) != 0 {
                        planeRow[x >> 3] |= UInt8(0x80 >> (x & 7))
                    }
                }
                if compression == .byteRun1 {
                    rawBody.append(contentsOf: packByteRun1(planeRow))
                } else {
                    rawBody.append(contentsOf: planeRow)
                }
            }
            if includeMaskPlane, let maskPixels {
                for i in 0..<rowBytes { planeRow[i] = 0 }
                for x in 0..<width {
                    if maskPixels[rowStart + x] != 0 {
                        planeRow[x >> 3] |= UInt8(0x80 >> (x & 7))
                    }
                }
                if compression == .byteRun1 {
                    rawBody.append(contentsOf: packByteRun1(planeRow))
                } else {
                    rawBody.append(contentsOf: planeRow)
                }
            }
        }

        chunks.append(makeChunk(tag: "BODY", payload: rawBody))
        return makeFORM(formType: "ILBM", chunks: chunks)
    }

    public static func encode8SVX(
        pcmSigned: Data,
        sampleRate: Int,
        volume64: Int = 64,
        name: String = "RipDeluxe Sample",
        annotation: String = "Ripped with RipDeluxe",
        loopEnabled: Bool = false,
        loopStart: Int = 0,
        loopLength: Int = 0
    ) -> Data {
        let totalLen = pcmSigned.count
        let oneShot: UInt32
        let repeatLen: UInt32

        if loopEnabled && totalLen > 0 {
            let clampedStart = min(max(0, loopStart), totalLen)
            let rawRepeat = loopLength > 0 ? loopLength : (totalLen - clampedStart)
            let clampedRepeat = min(max(0, rawRepeat), totalLen - clampedStart)
            oneShot = UInt32(clampedStart)
            repeatLen = UInt32(clampedRepeat)
        } else {
            oneShot = UInt32(totalLen)
            repeatLen = 0
        }

        let clampedRate = UInt16(min(max(sampleRate, 1), Int(UInt16.max)))
        let volFixed = UInt32(min(0x10000, max(0, (volume64 * 0x10000) / 64)))

        var vhdr = Data()
        appendUInt32BE(&vhdr, oneShot)
        appendUInt32BE(&vhdr, repeatLen)
        appendUInt32BE(&vhdr, 0) // samplesPerHiCycle
        appendUInt16BE(&vhdr, clampedRate)
        vhdr.append(1) // ctOctave
        vhdr.append(0) // sCompression (none)
        appendUInt32BE(&vhdr, volFixed)

        let nameData = Data(name.utf8.prefix(64))
        let annoData = Data(annotation.utf8.prefix(128))

        let chunks: [Data] = [
            makeChunk(tag: "VHDR", payload: vhdr),
            makeChunk(tag: "NAME", payload: nameData),
            makeChunk(tag: "ANNO", payload: annoData),
            makeChunk(tag: "BODY", payload: pcmSigned)
        ]
        return makeFORM(formType: "8SVX", chunks: chunks)
    }

    public static func packByteRun1(_ bytes: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        let n = bytes.count
        var i = 0

        while i < n {
            // Check for run of identical bytes (up to 128)
            var runLen = 1
            while i + runLen < n && runLen < 128 && bytes[i + runLen] == bytes[i] {
                runLen += 1
            }
            if runLen >= 3 {
                out.append(UInt8(257 - runLen))
                out.append(bytes[i])
                i += runLen
                continue
            }

            // Collect literal run (up to 128)
            let litStart = i
            i += 1
            while i < n && (i - litStart) < 128 {
                if i + 2 < n && bytes[i] == bytes[i + 1] && bytes[i] == bytes[i + 2] {
                    break
                }
                i += 1
            }
            let litCount = i - litStart
            out.append(UInt8(litCount - 1))
            out.append(contentsOf: bytes[litStart..<i])
        }

        return out
    }

    private static func makeChunk(tag: String, payload: Data) -> Data {
        var data = Data()
        data.reserveCapacity(8 + payload.count + (payload.count & 1))
        data.append(contentsOf: tag.utf8.prefix(4))
        appendUInt32BE(&data, UInt32(payload.count))
        data.append(payload)
        if (payload.count & 1) == 1 {
            data.append(0)
        }
        return data
    }

    private static func makeFORM(formType: String, chunks: [Data]) -> Data {
        let bodyLen = 4 + chunks.reduce(0) { $0 + $1.count }
        var form = Data()
        form.reserveCapacity(8 + bodyLen)
        form.append(contentsOf: "FORM".utf8)
        appendUInt32BE(&form, UInt32(bodyLen))
        form.append(contentsOf: formType.utf8.prefix(4))
        for chunk in chunks {
            form.append(chunk)
        }
        return form
    }

    private static func appendUInt16BE(_ data: inout Data, _ v: UInt16) {
        data.append(UInt8((v >> 8) & 0xFF))
        data.append(UInt8(v & 0xFF))
    }

    private static func appendUInt32BE(_ data: inout Data, _ v: UInt32) {
        data.append(UInt8((v >> 24) & 0xFF))
        data.append(UInt8((v >> 16) & 0xFF))
        data.append(UInt8((v >> 8) & 0xFF))
        data.append(UInt8(v & 0xFF))
    }
}

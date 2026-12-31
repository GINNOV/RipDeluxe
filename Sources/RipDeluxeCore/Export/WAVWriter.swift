import Foundation

public enum WAVWriter {
    /// Encodes 8-bit signed Amiga PCM into a standard mono 8-bit unsigned RIFF/WAVE file.
    public static func encodeWAV(pcmSigned: Data, sampleRate: Int) -> Data {
        let rate = UInt32(max(1, sampleRate))
        let dataSize = UInt32(pcmSigned.count)
        let riffSize = 36 + dataSize

        var wav = Data()
        wav.reserveCapacity(44 + pcmSigned.count)

        // RIFF header
        wav.append(contentsOf: "RIFF".utf8)
        appendUInt32LE(&wav, riffSize)
        wav.append(contentsOf: "WAVE".utf8)

        // fmt chunk
        wav.append(contentsOf: "fmt ".utf8)
        appendUInt32LE(&wav, 16) // PCM chunk size
        appendUInt16LE(&wav, 1)  // PCM format
        appendUInt16LE(&wav, 1)  // mono
        appendUInt32LE(&wav, rate)
        appendUInt32LE(&wav, rate) // byte rate (mono 8-bit)
        appendUInt16LE(&wav, 1)  // block align
        appendUInt16LE(&wav, 8)  // bits per sample

        // data chunk
        wav.append(contentsOf: "data".utf8)
        appendUInt32LE(&wav, dataSize)
        let base = pcmSigned.startIndex
        for i in 0..<pcmSigned.count {
            wav.append(pcmSigned[base + i] ^ 0x80)
        }
        return wav
    }

    private static func appendUInt16LE(_ data: inout Data, _ v: UInt16) {
        data.append(UInt8(v & 0xFF))
        data.append(UInt8((v >> 8) & 0xFF))
    }

    private static func appendUInt32LE(_ data: inout Data, _ v: UInt32) {
        data.append(UInt8(v & 0xFF))
        data.append(UInt8((v >> 8) & 0xFF))
        data.append(UInt8((v >> 16) & 0xFF))
        data.append(UInt8((v >> 24) & 0xFF))
    }
}

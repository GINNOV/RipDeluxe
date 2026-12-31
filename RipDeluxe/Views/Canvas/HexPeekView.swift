import RipDeluxeCore
import SwiftUI

struct HexPeekView: View {
    @Environment(RipDeluxeState.self) private var state
    let compact: Bool

    var body: some View {
        let baseOffset = state.mode == .audio ? state.audioParams.offset : state.planarParams.offset
        let rowCount = compact ? 5 : 32
        let bytesPerRow = 16
        let lines = buildLines(start: baseOffset, rowCount: rowCount, bytesPerRow: bytesPerRow)

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(lines, id: \.offset) { line in
                    HStack(spacing: 12) {
                        Text(String(format: "%06X", line.offset))
                            .foregroundStyle(.secondary)
                        Text(line.hex)
                        Text(line.ascii)
                            .foregroundStyle(.cyan.opacity(0.85))
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(Color(red: 0.05, green: 0.06, blue: 0.08))
    }

    private struct HexLine {
        let offset: Int
        let hex: String
        let ascii: String
    }

    private func buildLines(start: Int, rowCount: Int, bytesPerRow: Int) -> [HexLine] {
        guard let source = state.source else { return [] }
        let aligned = (start / bytesPerRow) * bytesPerRow
        var lines: [HexLine] = []
        lines.reserveCapacity(rowCount)
        for r in 0..<rowCount {
            let rowStart = aligned + r * bytesPerRow
            if rowStart >= source.count { break }
            let slice = source.clampedSlice(offset: rowStart, length: bytesPerRow)
            var hexParts: [String] = []
            var asciiChars: [Character] = []
            for idx in 0..<bytesPerRow {
                if idx < slice.count {
                    let b = slice[slice.startIndex + idx]
                    hexParts.append(String(format: "%02X", b))
                    asciiChars.append((b >= 0x20 && b <= 0x7E) ? Character(UnicodeScalar(b)) : ".")
                } else {
                    hexParts.append("  ")
                    asciiChars.append(" ")
                }
            }
            lines.append(HexLine(offset: rowStart, hex: hexParts.joined(separator: " "), ascii: String(asciiChars)))
        }
        return lines
    }
}

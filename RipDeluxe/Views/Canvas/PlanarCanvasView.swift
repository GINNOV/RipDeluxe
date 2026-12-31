import RipDeluxeCore
import SwiftUI

struct PlanarCanvasView: View {
    @Environment(RipDeluxeState.self) private var state
    @FocusState private var canvasFocused: Bool

    var body: some View {
        @Bindable var state = state

        VStack(spacing: 0) {
            ScrollView([.horizontal, .vertical]) {
                ZStack {
                    if let cgImage = state.renderedImage {
                        let zoom = CGFloat(max(1, state.canvasZoom))
                        let dispW = CGFloat(cgImage.width) * zoom
                        let dispH = CGFloat(cgImage.height) * zoom

                        Image(decorative: cgImage, scale: 1.0, orientation: .up)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: dispW, height: dispH)
                            .background(checkerboard)
                            .overlay {
                                if state.showTileGrid, let decoded = state.decodedResult, decoded.frameCount > 1 {
                                    tileGridOverlay(decoded: decoded, zoom: zoom)
                                }
                            }
                            .overlay(
                                Rectangle()
                                    .stroke(Color.white.opacity(0.18), lineWidth: 1)
                            )
                            .padding(24)
                    } else {
                        Text("No decoded pixels")
                            .foregroundStyle(.secondary)
                            .padding(48)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(red: 0.08, green: 0.09, blue: 0.11))
            .focusable()
            .focused($canvasFocused)
            .onTapGesture { canvasFocused = true }
            .onKeyPress(phases: .down, action: handleKeyPress)

            Divider()

            // Compact footer bar
            HStack(spacing: 14) {
                Text(BinarySource.formatHexOffset(state.planarParams.offset))
                    .font(.caption.monospacedDigit().weight(.medium))

                if let decoded = state.decodedResult {
                    Text("\(decoded.width)×\(decoded.height)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text("\(decoded.bitplanes) bpl")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text("Rec \(decoded.singleFrameBytes) B")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if let adf = state.source?.adfInfo {
                    Text("Track \(adf.geometry.track(forOffset: state.planarParams.offset))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Toggle("Grid", isOn: $state.showTileGrid)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)

                Toggle("Hex", isOn: $state.showHexPeek)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)

                HStack(spacing: 4) {
                    Button { state.canvasZoom = max(1, state.canvasZoom - 1) } label: {
                        Image(systemName: "minus.magnifyingglass")
                    }
                    .buttonStyle(.borderless)
                    Text("\(state.canvasZoom)×")
                        .font(.caption.monospacedDigit())
                        .frame(width: 28)
                    Button { state.canvasZoom = min(16, state.canvasZoom + 1) } label: {
                        Image(systemName: "plus.magnifyingglass")
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(nsColor: .controlBackgroundColor))
        }
    }

    private var checkerboard: some View {
        Canvas { ctx, size in
            let cell: CGFloat = 12
            let c1 = Color.white.opacity(0.05)
            let c2 = Color.black.opacity(0.22)
            let cols = Int(ceil(size.width / cell))
            let rows = Int(ceil(size.height / cell))
            for r in 0..<rows {
                for c in 0..<cols {
                    let color = (r + c).isMultiple(of: 2) ? c1 : c2
                    ctx.fill(Path(CGRect(x: CGFloat(c) * cell, y: CGFloat(r) * cell, width: cell, height: cell)), with: .color(color))
                }
            }
        }
    }

    private func tileGridOverlay(decoded: DecodedPlanarResult, zoom: CGFloat) -> some View {
        Canvas { ctx, size in
            var path = Path()
            let cw = CGFloat(decoded.cellWidth) * zoom
            let ch = CGFloat(decoded.cellHeight) * zoom
            var x = cw
            while x < size.width {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                x += cw
            }
            var y = ch
            while y < size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += ch
            }
            ctx.stroke(path, with: .color(.cyan.opacity(0.45)), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }

    private func handleKeyPress(_ press: KeyPress) -> KeyPress.Result {
        switch press.key {
        case .leftArrow:
            if press.modifiers.contains(.option) {
                state.stepFrame(-1)
            } else if press.modifiers.contains(.shift) {
                state.stepRow(-1)
            } else {
                state.stepByte(-1)
            }
            return .handled
        case .rightArrow:
            if press.modifiers.contains(.option) {
                state.stepFrame(1)
            } else if press.modifiers.contains(.shift) {
                state.stepRow(1)
            } else {
                state.stepByte(1)
            }
            return .handled
        case .upArrow:
            state.stepRow(-1)
            return .handled
        case .downArrow:
            state.stepRow(1)
            return .handled
        case "[":
            state.adjustWidth(-16)
            return .handled
        case "]":
            state.adjustWidth(16)
            return .handled
        default:
            if let ch = press.characters.first, let num = Int(String(ch)), (1...6).contains(num) {
                state.setBitplanes(num)
                return .handled
            }
            return .ignored
        }
    }
}

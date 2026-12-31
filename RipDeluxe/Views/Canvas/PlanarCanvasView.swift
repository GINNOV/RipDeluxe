import RipDeluxeCore
import SwiftUI

struct PlanarCanvasView: View {
    @Environment(RipDeluxeState.self) private var state
    @FocusState private var canvasFocused: Bool

    var body: some View {
        @Bindable var state = state

        VStack(spacing: 0) {
            GeometryReader { geo in
                let scale = effectiveScale(viewportSize: geo.size)
                let imgW = CGFloat(state.renderedImage?.width ?? 0)
                let imgH = CGFloat(state.renderedImage?.height ?? 0)
                let dispW = max(1, (imgW * scale).rounded())
                let dispH = max(1, (imgH * scale).rounded())
                let canvasW = max(geo.size.width, dispW + 48)
                let canvasH = max(geo.size.height, dispH + 48)

                ScrollView([.horizontal, .vertical]) {
                    ZStack {
                        if let cgImage = state.renderedImage {
                            Image(decorative: cgImage, scale: 1.0, orientation: .up)
                                .interpolation(.none)
                                .resizable()
                                .frame(width: dispW, height: dispH)
                                .background(checkerboard)
                                .overlay {
                                    if state.showTileGrid, let decoded = state.decodedResult, decoded.frameCount > 1 {
                                        tileGridOverlay(decoded: decoded, zoom: scale)
                                    }
                                }
                                .overlay(
                                    Rectangle()
                                        .stroke(Color.white.opacity(0.18), lineWidth: 1)
                                )
                        } else {
                            Text("No decoded pixels")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: canvasW, height: canvasH)
                    .id("\(state.renderedImage?.width ?? 0)x\(state.renderedImage?.height ?? 0)-\(Int(dispW))x\(Int(dispH))-\(state.fitCanvasToViewport)")
                }
                .background(Color(red: 0.08, green: 0.09, blue: 0.11))
                .focusable()
                .focused($canvasFocused)
                .onTapGesture { canvasFocused = true }
                .onKeyPress(phases: .down, action: handleKeyPress)
            }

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

                HStack(spacing: 6) {
                    Button {
                        state.toggleFitToViewport()
                    } label: {
                        Text("Fit")
                            .font(.caption.weight(state.fitCanvasToViewport ? .semibold : .regular))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .tint(state.fitCanvasToViewport ? .accentColor : .secondary)

                    Button { state.zoomOut() } label: {
                        Image(systemName: "minus.magnifyingglass")
                    }
                    .buttonStyle(.borderless)
                    Text(zoomLabel)
                        .font(.caption.monospacedDigit())
                        .frame(minWidth: 36)
                    Button { state.zoomIn() } label: {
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

    private func effectiveScale(viewportSize: CGSize) -> CGFloat {
        guard let cgImage = state.renderedImage, cgImage.width > 0, cgImage.height > 0 else {
            return CGFloat(max(1, state.canvasZoom))
        }
        guard state.fitCanvasToViewport else {
            return CGFloat(max(1, state.canvasZoom))
        }
        let availW = max(64, viewportSize.width - 48)
        let availH = max(64, viewportSize.height - 48)
        let rawScale = min(availW / CGFloat(cgImage.width), availH / CGFloat(cgImage.height))
        if rawScale >= 1.0 {
            return floor(min(16.0, rawScale))
        }
        return max(0.05, rawScale)
    }

    private var zoomLabel: String {
        state.fitCanvasToViewport ? "Fit" : "\(state.canvasZoom)×"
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

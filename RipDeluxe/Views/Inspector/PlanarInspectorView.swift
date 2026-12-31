import RipDeluxeCore
import SwiftUI

struct PlanarInspectorView: View {
    @Environment(RipDeluxeState.self) private var state
    @State private var offsetText = "0x000000"
    @State private var paletteOffsetText = "0x000000"
    @State private var inlineRelOffset = 720
    @State private var inlineCount = 32

    var body: some View {
        @Bindable var state = state

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if state.mode == .audio {
                    audioInspectorSection
                } else {
                    planarInspectorSection
                    Divider()
                    paletteInspectorSection
                }
            }
            .padding(14)
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
        .onAppear { syncOffsetText() }
        .onChange(of: state.planarParams.offset) { _, _ in syncOffsetText() }
        .onChange(of: state.audioParams.offset) { _, _ in syncOffsetText() }
        .onChange(of: state.mode) { _, _ in syncOffsetText() }
    }

    private var planarInspectorSection: some View {
        @Bindable var state = state

        return VStack(alignment: .leading, spacing: 10) {
            Text("PLANAR")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Picker("Layout", selection: $state.planarParams.layout) {
                ForEach(PlanarLayout.allCases) { layout in
                    Text(layout.displayName).tag(layout)
                }
            }
            .onChange(of: state.planarParams.layout) { _, newLayout in
                state.planarParams.bitplanes = newLayout.effectiveBitplanes(requested: state.planarParams.bitplanes)
                if newLayout.isFixedSpriteWidth {
                    state.planarParams.width = 16
                }
                state.schedulePlanarRender()
            }

            // Offset input + step buttons
            HStack(spacing: 6) {
                Text("Offset")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .leading)
                TextField("0x000000", text: $offsetText)
                    .textFieldStyle(.roundedBorder)
                    .font(.callout.monospaced())
                    .onSubmit {
                        if let parsed = BinarySource.parseHexOrDecimal(offsetText) {
                            state.jumpToOffset(parsed)
                        }
                    }
            }

            HStack(spacing: 4) {
                stepButton("-Frame") { state.stepFrame(-1) }
                stepButton("-Row") { state.stepRow(-1) }
                stepButton("-1") { state.stepByte(-1) }
                stepButton("+1") { state.stepByte(1) }
                stepButton("+Row") { state.stepRow(1) }
                stepButton("+Frame") { state.stepFrame(1) }
            }

            // Geometry
            numericRow(label: "Width", value: $state.planarParams.width, range: 8...1024, step: 8)
                .disabled(state.planarParams.layout.isFixedSpriteWidth)
            numericRow(label: "Height", value: $state.planarParams.height, range: 1...1024, step: 1)
            numericRow(label: "Modulo", value: $state.planarParams.modulo, range: 0...512, step: 2)

            if state.planarParams.layout.isFixedSpriteWidth {
                Toggle("Skip control words", isOn: $state.planarParams.skipSpriteControlWords)
                    .onChange(of: state.planarParams.skipSpriteControlWords) { _, _ in state.schedulePlanarRender() }
            }

            if state.planarParams.layout == .bobWithMask {
                Toggle("Highlight mask", isOn: $state.planarParams.showMaskOverlay)
                    .onChange(of: state.planarParams.showMaskOverlay) { _, _ in state.schedulePlanarRender() }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Bitplanes")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Bitplanes", selection: $state.planarParams.bitplanes) {
                    ForEach(Array(state.planarParams.layout.effectiveBitplanesRange), id: \.self) { bpl in
                        Text("\(bpl)").tag(bpl)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: state.planarParams.bitplanes) { _, _ in state.schedulePlanarRender() }
            }

            Divider()

            Text("SHEET")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            numericRow(label: "Frames", value: $state.planarParams.frameCount, range: 1...512, step: 1)
            numericRow(label: "Columns", value: $state.planarParams.gridColumns, range: 1...64, step: 1)
            numericRow(label: "Stride", value: $state.planarParams.recordStride, range: 0...65536, step: 2)
        }
        .onChange(of: state.planarParams.width) { _, _ in state.schedulePlanarRender() }
        .onChange(of: state.planarParams.height) { _, _ in state.schedulePlanarRender() }
        .onChange(of: state.planarParams.modulo) { _, _ in state.schedulePlanarRender() }
        .onChange(of: state.planarParams.frameCount) { _, _ in state.schedulePlanarRender() }
        .onChange(of: state.planarParams.gridColumns) { _, _ in state.schedulePlanarRender() }
        .onChange(of: state.planarParams.recordStride) { _, _ in state.schedulePlanarRender() }
    }

    private var paletteInspectorSection: some View {
        let activePalette = state.decodedResult?.palette ?? RGBColor.grayscale(count: 32)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("PALETTE")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Scan Nearby") {
                    state.scanPalettesNearCursor()
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }

            // Palette swatches
            let cols = Array(repeating: GridItem(.flexible(), spacing: 3), count: 8)
            LazyVGrid(columns: cols, spacing: 3) {
                ForEach(Array(activePalette.prefix(32).enumerated()), id: \.offset) { idx, c in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color(red: Double(c.r) / 255.0, green: Double(c.g) / 255.0, blue: Double(c.b) / 255.0))
                        .frame(height: 18)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(.white.opacity(0.15), lineWidth: 0.5))
                        .help("#\(idx) \(c.amigaHex) \(c.hexRGB)")
                }
            }

            HStack(spacing: 6) {
                Button("Gray") {
                    state.planarParams.paletteSource = .grayscale
                    state.schedulePlanarRender()
                }
                .controlSize(.small)
                Button("Workbench") {
                    state.planarParams.paletteSource = .workbenchPreset
                    state.schedulePlanarRender()
                }
                .controlSize(.small)
            }

            HStack(spacing: 6) {
                TextField("Offset", text: $paletteOffsetText)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption.monospaced())
                Button("Use $0RGB") {
                    if let parsed = BinarySource.parseHexOrDecimal(paletteOffsetText) {
                        state.planarParams.paletteSource = .offset(parsed, count: 1 << state.planarParams.bitplanes)
                        state.schedulePlanarRender()
                    }
                }
                .controlSize(.small)
            }

            HStack(spacing: 6) {
                TextField("Rel", value: $inlineRelOffset, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption.monospaced())
                    .frame(width: 56)
                TextField("Col", value: $inlineCount, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption.monospaced())
                    .frame(width: 44)
                Button("Inline") {
                    state.planarParams.paletteSource = .inlinePerRecord(relativeOffset: inlineRelOffset, count: inlineCount)
                    state.schedulePlanarRender()
                }
                .controlSize(.small)
            }

            if !state.detectedPalettes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(state.detectedPalettes.prefix(12)) { pal in
                        Button {
                            state.applyDetectedPalette(pal)
                        } label: {
                            HStack(spacing: 6) {
                                HStack(spacing: 1) {
                                    ForEach(Array(pal.colors.prefix(6).enumerated()), id: \.offset) { _, c in
                                        Rectangle()
                                            .fill(Color(red: Double(c.r) / 255.0, green: Double(c.g) / 255.0, blue: Double(c.b) / 255.0))
                                            .frame(width: 6, height: 10)
                                    }
                                }
                                Text(pal.label)
                                    .font(.caption2)
                                    .lineLimit(1)
                                Spacer()
                                Text(BinarySource.formatHexOffset(pal.offset))
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 3)
                            .padding(.horizontal, 6)
                            .background(state.selectedPaletteID == pal.id ? Color.accentColor.opacity(0.22) : Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var audioInspectorSection: some View {
        @Bindable var state = state

        return VStack(alignment: .leading, spacing: 10) {
            Text("PAULA AUDIO")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                Text("Offset")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .leading)
                TextField("0x000000", text: $offsetText)
                    .textFieldStyle(.roundedBorder)
                    .font(.callout.monospaced())
                    .onSubmit {
                        if let parsed = BinarySource.parseHexOrDecimal(offsetText) {
                            state.jumpToOffset(parsed)
                        }
                    }
            }

            numericRow(label: "Length", value: $state.audioParams.length, range: 2...524288, step: 256)
            numericRow(label: "Period", value: $state.audioParams.period, range: 124...65535, step: 1)
            numericRow(label: "Loop At", value: $state.audioParams.loopStart, range: 0...524288, step: 64)
            numericRow(label: "Loop Len", value: $state.audioParams.loopLength, range: 0...524288, step: 64)

            HStack {
                Text("Rate")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .leading)
                Text("\(PaulaAudio.roundedSampleRate(period: state.audioParams.period, clock: state.audioParams.clock)) Hz")
                    .font(.callout.monospacedDigit())
                Spacer()
            }

            Divider()

            VStack(spacing: 6) {
                Button("Open in AuDeluxe") { state.openInAuDeluxe() }
                    .frame(maxWidth: .infinity)
                    .buttonStyle(.borderedProminent)
                Button("Export IFF 8SVX…") { state.exportCurrent8SVX() }
                    .frame(maxWidth: .infinity)
                Button("Export WAV…") { state.exportCurrentWAV() }
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func numericRow(label: String, value: Binding<Int>, range: ClosedRange<Int>, step: Int) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .leading)
            TextField(label, value: value, format: .number)
                .textFieldStyle(.roundedBorder)
                .font(.callout.monospacedDigit())
            Stepper("", value: value, in: range, step: step)
                .labelsHidden()
        }
    }

    private func stepButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(label, action: action)
            .controlSize(.mini)
            .font(.caption2)
    }

    private func syncOffsetText() {
        let active = state.mode == .audio ? state.audioParams.offset : state.planarParams.offset
        offsetText = BinarySource.formatHexOffset(active)
    }
}

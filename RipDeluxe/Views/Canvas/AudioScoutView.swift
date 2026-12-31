import RipDeluxeCore
import SwiftUI

struct AudioScoutView: View {
    @Environment(RipDeluxeState.self) private var state
    @FocusState private var isFocused: Bool

    var body: some View {
        @Bindable var state = state

        VStack(spacing: 16) {
            // Waveform Canvas
            waveformView
                .frame(minHeight: 220, maxHeight: .infinity)
                .background(Color(red: 0.06, green: 0.07, blue: 0.09), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.12), lineWidth: 1))
                .padding(.horizontal, 20)
                .padding(.top, 20)

            // Transport & Paula controls
            HStack(spacing: 16) {
                Button {
                    state.toggleAudioPlayback()
                } label: {
                    Label(state.audioPlayer.isPlaying ? "Stop" : "Play", systemImage: state.audioPlayer.isPlaying ? "stop.fill" : "play.fill")
                        .frame(minWidth: 72)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.space, modifiers: [])

                Toggle("Loop", isOn: $state.audioParams.loopEnabled)
                    .toggleStyle(.checkbox)
                    .keyboardShortcut("l", modifiers: .command)

                Divider().frame(height: 20)

                Picker("Clock", selection: $state.audioParams.clock) {
                    ForEach(PaulaClock.allCases) { clk in
                        Text(clk.displayName).tag(clk)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 120)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Period \(state.audioParams.period) · \(PaulaAudio.roundedSampleRate(period: state.audioParams.period, clock: state.audioParams.clock)) Hz")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { Double(state.audioParams.period) },
                            set: { state.audioParams.period = Int($0) }
                        ),
                        in: 124...1000
                    )
                    .frame(width: 180)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Vol \(state.audioParams.volume)/64")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { Double(state.audioParams.volume) },
                            set: { state.audioParams.volume = Int($0) }
                        ),
                        in: 0...64
                    )
                    .frame(width: 110)
                }

                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
        .focusable()
        .focused($isFocused)
        .onChange(of: state.audioParams.offset) { _, _ in state.refreshWaveform() }
        .onChange(of: state.audioParams.length) { _, _ in state.refreshWaveform() }
    }

    private var waveformView: some View {
        GeometryReader { geo in
            Canvas { ctx, size in
                let midY = size.height / 2

                // Center axis
                var axis = Path()
                axis.move(to: CGPoint(x: 0, y: midY))
                axis.addLine(to: CGPoint(x: size.width, y: midY))
                ctx.stroke(axis, with: .color(.white.opacity(0.15)), lineWidth: 1)

                let buckets = state.waveformBuckets
                guard !buckets.isEmpty else { return }

                // Loop highlight region
                if state.audioParams.loopEnabled && state.audioParams.length > 0 {
                    let startRatio = CGFloat(min(state.audioParams.loopStart, state.audioParams.length)) / CGFloat(state.audioParams.length)
                    let loopLen = state.audioParams.loopLength > 0 ? state.audioParams.loopLength : (state.audioParams.length - state.audioParams.loopStart)
                    let endRatio = CGFloat(min(state.audioParams.loopStart + loopLen, state.audioParams.length)) / CGFloat(state.audioParams.length)
                    let loopRect = CGRect(x: startRatio * size.width, y: 0, width: max(2, (endRatio - startRatio) * size.width), height: size.height)
                    ctx.fill(Path(loopRect), with: .color(.orange.opacity(0.12)))
                }

                // Min/Max waveform bars
                let barW = size.width / CGFloat(buckets.count)
                var path = Path()
                for (i, b) in buckets.enumerated() {
                    let x = CGFloat(i) * barW + barW / 2
                    let yMin = midY - CGFloat(b.max) * (midY - 8)
                    let yMax = midY - CGFloat(b.min) * (midY - 8)
                    path.move(to: CGPoint(x: x, y: yMin))
                    path.addLine(to: CGPoint(x: x, y: max(yMin + 1, yMax)))
                }
                ctx.stroke(path, with: .color(.orange), lineWidth: max(1, barW * 0.7))
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard state.audioParams.loopEnabled, geo.size.width > 0 else { return }
                        let ratio = max(0, min(1, value.location.x / geo.size.width))
                        state.audioParams.loopStart = Int(ratio * Double(state.audioParams.length))
                        state.audioParams.loopLength = 0
                    }
            )
        }
    }
}

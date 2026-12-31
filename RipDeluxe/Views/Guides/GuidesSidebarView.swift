import RipDeluxeCore
import SwiftUI

struct GuidesSidebarView: View {
    @Environment(RipDeluxeState.self) private var state

    private var track: RipGuideTrack {
        RipGuideCatalog.track(for: state.selectedGuideTrack)
    }

    private var selectedStepIndex: Int {
        track.steps.firstIndex(where: { $0.id == state.selectedGuideStepID }) ?? 0
    }

    private var selectedStep: RipGuideStep? {
        guard !track.steps.isEmpty else { return nil }
        return track.steps[selectedStepIndex]
    }

    private var completedCount: Int {
        track.steps.filter { state.completedGuideStepIDs.contains($0.id) }.count
    }

    private var canApplySelectedAction: Bool {
        guard let step = selectedStep, step.action != nil else { return false }
        if state.selectedGuideTrack == .quickstart { return true }
        return state.source != nil
    }

    var body: some View {
        @Bindable var state = state

        VStack(alignment: .leading, spacing: 0) {
            // Header
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Guides", systemImage: "book.fill")
                        .font(.headline)
                        .foregroundStyle(Color.accentColor)
                    Spacer()
                    Text("\(completedCount)/\(track.steps.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button {
                        state.showGuides = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Hide Guides")
                }

                Picker("Track", selection: Binding(
                    get: { state.selectedGuideTrack },
                    set: { state.selectGuideTrack($0) }
                )) {
                    ForEach(RipGuideTrackID.allCases) { id in
                        Text(id.shortTitle).tag(id)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                ProgressView(value: Double(completedCount), total: Double(max(track.steps.count, 1)))
                    .tint(Color.accentColor)
            }
            .padding(14)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            // Context banners
            if state.selectedGuideTrack == .quickstart && !state.isPracticeDiskLoaded {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Built-in Practice Disk")
                            .font(.caption.weight(.semibold))
                        Text("Synthetic binary with every format.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Load") {
                        state.loadPracticeDisk()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.accentColor.opacity(0.1))
                Divider()
            } else if state.selectedGuideTrack == .amegas && !state.isAmegasADFLoaded {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Needs Amegas (1987) ADF")
                            .font(.caption.weight(.semibold))
                        Text("Presets target the 880 KB disk.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Open…") {
                        state.openPanel()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.orange.opacity(0.1))
                Divider()
            }

            // Numbered step pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(track.steps) { step in
                        let isSelected = step.id == selectedStep?.id
                        let isDone = state.completedGuideStepIDs.contains(step.id)
                        Button {
                            state.selectedGuideStepID = step.id
                        } label: {
                            HStack(spacing: 3) {
                                if isDone {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9, weight: .bold))
                                }
                                Text("\(step.stepNumber)")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                            }
                            .frame(minWidth: 26, minHeight: 24)
                            .padding(.horizontal, 4)
                            .background(
                                isSelected
                                    ? Color.accentColor
                                    : (isDone ? Color.green.opacity(0.22) : Color.white.opacity(0.06)),
                                in: RoundedRectangle(cornerRadius: 6)
                            )
                            .foregroundStyle(isSelected ? .white : (isDone ? .green : .primary))
                        }
                        .buttonStyle(.plain)
                        .help(step.title)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }

            Divider()

            // Active step detail
            if let step = selectedStep {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        // Tag & title
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Text(step.tag.uppercased())
                                    .font(.caption2.bold())
                                    .foregroundStyle(.cyan)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.cyan.opacity(0.16), in: Capsule())

                                if state.completedGuideStepIDs.contains(step.id) {
                                    Label("Done", systemImage: "checkmark.circle.fill")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.green)
                                }
                            }

                            Text(step.title)
                                .font(.title3.bold())
                        }

                        // Goal callout
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "target")
                                .foregroundStyle(.yellow)
                                .padding(.top, 2)
                            Text(step.goal)
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.yellow.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))

                        // How to spot it
                        VStack(alignment: .leading, spacing: 4) {
                            Text("HOW TO SPOT IT")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(step.howToSpot)
                                .font(.callout)
                                .foregroundStyle(.primary.opacity(0.9))
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        // Actionable steps
                        VStack(alignment: .leading, spacing: 8) {
                            Text("TRY IT")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            ForEach(Array(step.trySteps.enumerated()), id: \.offset) { idx, line in
                                HStack(alignment: .top, spacing: 8) {
                                    Text("\(idx + 1).")
                                        .font(.caption.monospacedDigit().weight(.bold))
                                        .foregroundStyle(Color.accentColor)
                                        .frame(width: 16, alignment: .leading)
                                    Text(line)
                                        .font(.callout)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }

                        // Shortcut hint
                        if let hint = step.shortcutHint {
                            Text(hint)
                                .font(.caption.monospaced())
                                .foregroundStyle(.cyan)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.cyan.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                        }

                        // Action buttons
                        VStack(spacing: 8) {
                            if step.action != nil {
                                HStack(spacing: 8) {
                                    Button {
                                        state.applyGuideStep(step)
                                    } label: {
                                        Label("Apply Step", systemImage: "play.fill")
                                            .frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .disabled(!canApplySelectedAction)

                                    Button {
                                        state.bookmarkGuideStep(step)
                                    } label: {
                                        Label("Bookmark", systemImage: "bookmark")
                                    }
                                    .disabled(!canApplySelectedAction)
                                }
                            }

                            Button {
                                state.toggleGuideStepCompleted(step.id)
                            } label: {
                                let isDone = state.completedGuideStepIDs.contains(step.id)
                                Label(isDone ? "Completed" : "Mark Complete", systemImage: isDone ? "checkmark.circle.fill" : "circle")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(state.completedGuideStepIDs.contains(step.id) ? .green : .secondary)
                        }
                        .padding(.top, 4)
                    }
                    .padding(14)
                }
            }

            Divider()

            // Footer navigation
            HStack {
                Button {
                    let prev = max(0, selectedStepIndex - 1)
                    state.selectedGuideStepID = track.steps[prev].id
                } label: {
                    Label("Previous", systemImage: "chevron.left")
                }
                .disabled(selectedStepIndex == 0)

                Spacer()

                Button {
                    let next = min(track.steps.count - 1, selectedStepIndex + 1)
                    state.selectedGuideStepID = track.steps[next].id
                } label: {
                    Label("Next", systemImage: "chevron.right")
                        .labelStyle(.titleAndIcon)
                }
                .disabled(selectedStepIndex >= track.steps.count - 1)
            }
            .controlSize(.small)
            .padding(12)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(minWidth: 295, idealWidth: 325, maxWidth: 360)
        .background(Color(nsColor: .controlBackgroundColor))
    }
}

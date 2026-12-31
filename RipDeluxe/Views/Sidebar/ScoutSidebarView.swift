import RipDeluxeCore
import SwiftUI

struct ScoutSidebarView: View {
    @Environment(RipDeluxeState.self) private var state
    @State private var hoveredOffset: Int?

    private var activeOffset: Int {
        state.mode == .audio ? state.audioParams.offset : state.planarParams.offset
    }

    private var inspectedOffset: Int {
        hoveredOffset ?? activeOffset
    }

    private var inspectedBlock: EntropyBlock? {
        state.entropyBlocks.first(where: { inspectedOffset >= $0.offset && inspectedOffset < $0.offset + $0.length })
    }

    private var filteredHits: [CarvedHit] {
        let byCategory = state.selectedHitCategory.map { cat in
            state.carvedHits.filter { $0.category == cat }
        } ?? state.carvedHits

        let query = state.hitFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return byCategory }
        return byCategory.filter {
            $0.title.lowercased().contains(query)
            || $0.detail.lowercased().contains(query)
            || $0.category.displayName.lowercased().contains(query)
            || $0.kind.displayName.lowercased().contains(query)
        }
    }

    var body: some View {
        @Bindable var state = state

        VStack(alignment: .leading, spacing: 0) {
            // Entropy Minimap + live readout + legend
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("ENTROPY")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if state.isScanning {
                        ProgressView()
                            .controlSize(.mini)
                    } else if state.source != nil {
                        Text(offsetLabel(inspectedOffset))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                entropyStrip
                    .frame(height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.white.opacity(0.12), lineWidth: 1)
                    )

                // Live cursor/hover explanation
                if let blk = inspectedBlock {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(entropyColor(blk.classification))
                            .frame(width: 7, height: 7)
                        Text(shortEntropyLabel(blk.classification))
                            .font(.caption2.weight(.medium))
                        Spacer()
                        Text(String(format: "%.1f bits/B", blk.entropy))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                // Compact 5-color entropy legend
                HStack(spacing: 8) {
                    legendDot(color: entropyColor(.empty), label: "Empty")
                    legendDot(color: entropyColor(.structured), label: "Tables")
                    legendDot(color: entropyColor(.planarOrCode), label: "Visual")
                    legendDot(color: entropyColor(.pcmOrHigh), label: "Audio")
                    legendDot(color: entropyColor(.packedOrRandom), label: "Packed")
                }
            }
            .padding(12)

            Divider()

            // Detected header + filter
            HStack {
                Text("DETECTED (\(filteredHits.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 4)

            TextField("Filter hits…", text: $state.hitFilter)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .padding(.horizontal, 12)
                .padding(.bottom, 6)

            // Category filter pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    categoryFilterPill(title: "All", count: state.carvedHits.count, category: nil, color: .accentColor)
                    ForEach(CarvedHitCategory.allCases) { cat in
                        let count = state.carvedHits.filter { $0.category == cat }.count
                        if count > 0 {
                            categoryFilterPill(title: cat.displayName, count: count, category: cat, color: categoryColor(cat))
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            }

            List {
                if !filteredHits.isEmpty {
                    Section {
                        ForEach(filteredHits) { hit in
                            Button {
                                state.selectCarvedHit(hit)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Image(systemName: categoryIcon(hit.category))
                                            .font(.caption2)
                                            .foregroundStyle(categoryColor(hit.category))
                                            .frame(width: 12)
                                        Text(hit.title)
                                            .font(.callout.weight(.medium))
                                            .lineLimit(1)
                                        Spacer()
                                        Text(offsetLabel(hit.offset))
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.secondary)
                                    }
                                    HStack(spacing: 6) {
                                        Text(hit.category.displayName)
                                            .font(.system(size: 9, weight: .semibold))
                                            .foregroundStyle(categoryColor(hit.category))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(categoryColor(hit.category).opacity(0.16), in: Capsule())
                                        Text(hit.detail)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.vertical, 1)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(hit.category == .audio ? "Load in Audio Scout" : "Jump to Offset") {
                                    state.selectCarvedHit(hit)
                                }
                                if hit.length != nil {
                                    Button("Extract File…") {
                                        state.extractCarvedHit(hit)
                                    }
                                }
                            }
                        }
                    }
                } else if !state.isScanning {
                    Text("No matching signatures")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !state.bookmarks.isEmpty {
                    Section("BOOKMARKS (\(state.bookmarks.count))") {
                        ForEach(state.bookmarks) { bm in
                            Button {
                                state.restoreBookmark(bm)
                            } label: {
                                HStack {
                                    Image(systemName: bm.kind == .audio ? "waveform" : "photo")
                                        .foregroundStyle(.secondary)
                                    Text(bm.name)
                                        .font(.callout)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Delete", role: .destructive) {
                                    state.bookmarks.removeAll { $0.id == bm.id }
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
        }
    }

    private func categoryFilterPill(title: String, count: Int, category: CarvedHitCategory?, color: Color) -> some View {
        let isActive = state.selectedHitCategory == category
        return Button {
            state.selectedHitCategory = category
        } label: {
            Text("\(title) \(count)")
                .font(.system(size: 10, weight: isActive ? .semibold : .regular))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(isActive ? color.opacity(0.28) : Color.white.opacity(0.06), in: Capsule())
                .foregroundStyle(isActive ? color : .secondary)
        }
        .buttonStyle(.plain)
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 3) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var entropyStrip: some View {
        GeometryReader { geo in
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black.opacity(0.6)))
                let total = max(1, state.source?.count ?? 1)
                let blocks = state.entropyBlocks

                for block in blocks {
                    let x0 = CGFloat(block.offset) / CGFloat(total) * size.width
                    let x1 = CGFloat(block.offset + block.length) / CGFloat(total) * size.width
                    let barH = max(2, CGFloat(block.entropy / 8.0) * size.height)
                    let rect = CGRect(x: x0, y: size.height - barH, width: max(1, x1 - x0), height: barH)
                    ctx.fill(Path(rect), with: .color(entropyColor(block.classification)))
                }

                // Highlight carved hit positions along top edge by category
                for hit in state.carvedHits {
                    let x = CGFloat(hit.offset) / CGFloat(total) * size.width
                    let rect = CGRect(x: x, y: 0, width: 2, height: 8)
                    ctx.fill(Path(rect), with: .color(categoryColor(hit.category)))
                }

                // Active cursor line
                let cursorX = CGFloat(activeOffset) / CGFloat(total) * size.width
                let cursorRect = CGRect(x: max(0, min(size.width - 2, cursorX)), y: 0, width: 2, height: size.height)
                ctx.fill(Path(cursorRect), with: .color(.white))
            }
            .onContinuousHover { phase in
                switch phase {
                case .active(let loc):
                    guard let source = state.source, geo.size.width > 0 else { return }
                    let ratio = max(0, min(1, loc.x / geo.size.width))
                    hoveredOffset = Int(ratio * Double(source.count))
                case .ended:
                    hoveredOffset = nil
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard let source = state.source, geo.size.width > 0 else { return }
                        let ratio = max(0, min(1, value.location.x / geo.size.width))
                        state.jumpToOffset(Int(ratio * Double(source.count)))
                    }
            )
        }
    }

    private func offsetLabel(_ offset: Int) -> String {
        let hex = BinarySource.formatHexOffset(offset)
        if let adf = state.source?.adfInfo {
            return "T\(adf.geometry.track(forOffset: offset)) · \(hex)"
        }
        return hex
    }

    private func shortEntropyLabel(_ cls: EntropyClassification) -> String {
        switch cls {
        case .empty: return "Empty / zeros"
        case .structured: return "Tables / headers"
        case .planarOrCode: return "Visual / 68k code"
        case .pcmOrHigh: return "Audio / high density"
        case .packedOrRandom: return "Packed / random"
        }
    }

    private func entropyColor(_ cls: EntropyClassification) -> Color {
        switch cls {
        case .empty: return .gray.opacity(0.35)
        case .structured: return .blue.opacity(0.75)
        case .planarOrCode: return .teal.opacity(0.9)
        case .pcmOrHigh: return .orange.opacity(0.9)
        case .packedOrRandom: return .pink.opacity(0.95)
        }
    }

    private func categoryColor(_ cat: CarvedHitCategory) -> Color {
        switch cat {
        case .visual: return .green
        case .audio: return .orange
        case .palette: return .cyan
        case .data: return .purple
        }
    }

    private func categoryIcon(_ cat: CarvedHitCategory) -> String {
        switch cat {
        case .visual: return "photo"
        case .audio: return "waveform"
        case .palette: return "paintpalette"
        case .data: return "doc.text"
        }
    }
}

import RipDeluxeCore
import SwiftUI

struct ScoutSidebarView: View {
    @Environment(RipDeluxeState.self) private var state

    private var activeOffset: Int {
        state.mode == .audio ? state.audioParams.offset : state.planarParams.offset
    }

    private var filteredHits: [CarvedHit] {
        let query = state.hitFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return state.carvedHits }
        return state.carvedHits.filter {
            $0.title.lowercased().contains(query)
            || $0.detail.lowercased().contains(query)
            || $0.kind.displayName.lowercased().contains(query)
        }
    }

    var body: some View {
        @Bindable var state = state

        VStack(alignment: .leading, spacing: 0) {
            // Entropy Minimap
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("ENTROPY")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if state.isScanning {
                        ProgressView()
                            .controlSize(.mini)
                    } else if let source = state.source {
                        Text(BinarySource.formatHexOffset(activeOffset))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .help("Total: \(source.count) B")
                    }
                }

                entropyStrip
                    .frame(height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.white.opacity(0.12), lineWidth: 1)
                    )
            }
            .padding(12)

            Divider()

            // Detected containers & signatures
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

            List {
                if !filteredHits.isEmpty {
                    Section {
                        ForEach(filteredHits) { hit in
                            Button {
                                state.selectCarvedHit(hit)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(hitColor(hit.kind))
                                            .frame(width: 7, height: 7)
                                        Text(hit.title)
                                            .font(.callout.weight(.medium))
                                            .lineLimit(1)
                                        Spacer()
                                        Text(BinarySource.formatHexOffset(hit.offset))
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(hit.detail)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Jump to Offset") {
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
                    Text("No signatures detected")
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

                // Highlight carved hit positions
                for hit in state.carvedHits {
                    let x = CGFloat(hit.offset) / CGFloat(total) * size.width
                    let rect = CGRect(x: x, y: 0, width: 2, height: 8)
                    ctx.fill(Path(rect), with: .color(hitColor(hit.kind)))
                }

                // Active cursor line
                let cursorX = CGFloat(activeOffset) / CGFloat(total) * size.width
                let cursorRect = CGRect(x: max(0, min(size.width - 2, cursorX)), y: 0, width: 2, height: size.height)
                ctx.fill(Path(cursorRect), with: .color(.white))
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

    private func entropyColor(_ cls: EntropyClassification) -> Color {
        switch cls {
        case .empty: return .gray.opacity(0.25)
        case .structured: return .blue.opacity(0.65)
        case .planarOrCode: return .teal.opacity(0.85)
        case .pcmOrHigh: return .orange.opacity(0.85)
        case .packedOrRandom: return .pink.opacity(0.9)
        }
    }

    private func hitColor(_ kind: CarvedHitKind) -> Color {
        switch kind {
        case .iffILBM, .iffPBM: return .green
        case .iff8SVX: return .orange
        case .iffOther: return .mint
        case .amigaHunk: return .purple
        case .trackerModule: return .yellow
        case .packer: return .red
        case .copperList: return .cyan
        }
    }
}

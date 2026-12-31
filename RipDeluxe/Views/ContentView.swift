import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(RipDeluxeState.self) private var state

    var body: some View {
        @Bindable var state = state

        HStack(spacing: 0) {
            Group {
                if state.source == nil {
                    WelcomeDropView()
                } else {
                    NavigationSplitView {
                        ScoutSidebarView()
                            .navigationSplitViewColumnWidth(min: 215, ideal: 245, max: 300)
                    } detail: {
                        HSplitView {
                            VStack(spacing: 0) {
                                centerPane
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                                if state.mode != .hex && state.showHexPeek {
                                    Divider()
                                    HexPeekView(compact: true)
                                        .frame(height: 112)
                                }
                            }
                            .frame(minWidth: 420, maxWidth: .infinity)

                            if state.mode != .hex {
                                PlanarInspectorView()
                                    .frame(minWidth: 255, idealWidth: 280, maxWidth: 320)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if state.showGuides {
                Divider()
                GuidesSidebarView()
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Mode", selection: $state.mode) {
                    ForEach(WorkspaceMode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
                .disabled(state.source == nil)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                if state.source != nil {
                    Button {
                        state.addBookmark()
                    } label: {
                        Label("Bookmark", systemImage: "bookmark")
                    }

                    if state.mode == .audio {
                        Button {
                            state.openInAuDeluxe()
                        } label: {
                            Label("Open in AuDeluxe", systemImage: "waveform")
                        }

                        Menu("Export") {
                            Button("Export IFF 8SVX…") { state.exportCurrent8SVX() }
                            Button("Export WAV…") { state.exportCurrentWAV() }
                        }
                    } else {
                        Button {
                            state.editInPixDeluxe()
                        } label: {
                            Label("Edit in PixDeluxe", systemImage: "paintbrush.pointed")
                        }

                        Menu("Export") {
                            Button("Export IFF ILBM…") { state.exportCurrentILBM() }
                            Button("Export PNG…") { state.exportCurrentPNG() }
                        }
                    }
                }

                Button {
                    state.openPanel()
                } label: {
                    Label("Open", systemImage: "folder")
                }

                Button {
                    state.showGuides.toggle()
                } label: {
                    Label("Guides", systemImage: state.showGuides ? "book.fill" : "book")
                }
                .help("Toggle Guides (⇧⌘G)")
            }
        }
        .navigationTitle(windowTitle)
        .onDrop(of: [.fileURL], isTargeted: nil, perform: handleDrop)
        .overlay(alignment: .bottom) {
            if let message = state.statusMessage {
                Text(message)
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.12), lineWidth: 1))
                    .padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: state.statusMessage)
    }

    @ViewBuilder
    private var centerPane: some View {
        switch state.mode {
        case .visual:
            PlanarCanvasView()
        case .audio:
            AudioScoutView()
        case .hex:
            HexPeekView(compact: false)
        }
    }

    private var windowTitle: String {
        guard let source = state.source else { return "RipDeluxe" }
        let kb = ByteCountFormatter.string(fromByteCount: Int64(source.count), countStyle: .binary)
        return "\(source.fileName) — \(kb) · \(source.containerKind.shortLabel)"
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else if let direct = item as? URL {
                url = direct
            } else {
                url = nil
            }
            if let url {
                Task { @MainActor in
                    state.openURL(url)
                }
            }
        }
        return true
    }
}

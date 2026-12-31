import SwiftUI

struct RipDeluxeApp: App {
    @Environment(\.openWindow) private var openWindow
    @State private var state = RipDeluxeState()
    @StateObject private var updaterController = UpdaterController()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(state)
                .preferredColorScheme(.dark)
                .sheet(isPresented: $state.showSettings) {
                    SettingsView()
                        .preferredColorScheme(.dark)
                }
        }
        .defaultSize(width: 1320, height: 840)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About RipDeluxe") {
                    openWindow(id: "about")
                }
            }

            UpdaterCommands(updaterController: updaterController)

            CommandGroup(replacing: .newItem) {
                Button("Open Binary…") {
                    state.openPanel()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Open Practice Disk") {
                    state.loadPracticeDisk()
                }

                Button("Save Recipe…") {
                    state.saveRecipe()
                }
                .disabled(state.source == nil || state.bookmarks.isEmpty)
            }

            CommandGroup(after: .sidebar) {
                Button("Toggle Guides") {
                    state.showGuides.toggle()
                }
                .keyboardShortcut("g", modifiers: [.command, .shift])

                Divider()

                Button("Bookmark Current Region") {
                    state.addBookmark()
                }
                .keyboardShortcut("b", modifiers: .command)
                .disabled(state.source == nil)

                Button(state.mode == .audio ? "Open in AuDeluxe" : "Edit in PixDeluxe") {
                    if state.mode == .audio {
                        state.openInAuDeluxe()
                    } else {
                        state.editInPixDeluxe()
                    }
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(state.source == nil)

                Divider()

                Button("Zoom In") {
                    state.zoomIn()
                }
                .keyboardShortcut("+", modifiers: .command)

                Button("Zoom Out") {
                    state.zoomOut()
                }
                .keyboardShortcut("-", modifiers: .command)

                Button("Actual Size (1×)") {
                    state.setActualSize()
                }
                .keyboardShortcut("0", modifiers: .command)

                Button("Zoom to Fit") {
                    state.toggleFitToViewport()
                }
                .keyboardShortcut("9", modifiers: .command)
            }

            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    state.showSettings = true
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }

        Window("About RipDeluxe", id: "about") {
            AboutView()
                .preferredColorScheme(.dark)
        }
        .windowResizability(.contentSize)
    }
}

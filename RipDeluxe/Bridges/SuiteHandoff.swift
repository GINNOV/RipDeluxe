import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
enum SuiteHandoff {
    static let pixDeluxeBundleID = "com.theblifemovement.PixDeluxe"
    static let auDeluxeBundleID = "com.theblifemovement.AuDeluxe"

    static var isPixDeluxeInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: pixDeluxeBundleID) != nil
    }

    static var isAuDeluxeInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: auDeluxeBundleID) != nil
    }

    static func openInPixDeluxe(ilbmData: Data, suggestedName: String) -> Result<URL, HandoffError> {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: pixDeluxeBundleID) else {
            return .failure(.appNotInstalled("PixDeluxe", "https://github.com/GINNOV/PixDeluxe/releases/latest"))
        }
        return stageAndOpen(data: ilbmData, fileName: "\(safeBaseName(suggestedName)).iff", withAppAt: appURL, appName: "PixDeluxe")
    }

    static func openInAuDeluxe(svxData: Data, suggestedName: String) -> Result<URL, HandoffError> {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: auDeluxeBundleID) else {
            return .failure(.appNotInstalled("AuDeluxe", "https://github.com/GINNOV/AuDeluxe/releases/latest"))
        }
        return stageAndOpen(data: svxData, fileName: "\(safeBaseName(suggestedName)).8svx", withAppAt: appURL, appName: "AuDeluxe")
    }

    static func saveFile(data: Data, defaultName: String, allowedExtension: String) -> Bool {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = defaultName
        if let type = UTType(filenameExtension: allowedExtension) {
            panel.allowedContentTypes = [type]
        }
        guard panel.runModal() == .OK, let url = panel.url else {
            return false
        }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Export Failed"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return false
        }
    }

    static func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    enum HandoffError: LocalizedError {
        case appNotInstalled(String, String)
        case ioError(String)

        var errorDescription: String? {
            switch self {
            case .appNotInstalled(let name, let url):
                return "\(name) is not installed (\(url))."
            case .ioError(let msg):
                return msg
            }
        }
    }

    private static func stageAndOpen(data: Data, fileName: String, withAppAt appURL: URL, appName: String) -> Result<URL, HandoffError> {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("RipDeluxeHandoff-\(UUID().uuidString)", isDirectory: true)
        let fileURL = dir.appendingPathComponent(fileName)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            return .failure(.ioError("Could not stage \(fileName): \(error.localizedDescription)"))
        }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open([fileURL], withApplicationAt: appURL, configuration: config) { _, error in
            if let error {
                Task { @MainActor in
                    let alert = NSAlert()
                    alert.alertStyle = .informational
                    alert.messageText = "Could not open in \(appName)"
                    alert.informativeText = "\(error.localizedDescription)\n\nFile staged at \(fileURL.path)."
                    alert.addButton(withTitle: "Reveal in Finder")
                    alert.addButton(withTitle: "OK")
                    if alert.runModal() == .alertFirstButtonReturn {
                        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                    }
                }
            }
        }
        return .success(fileURL)
    }

    private static func safeBaseName(_ raw: String) -> String {
        let cleaned = raw
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "rip_asset" : cleaned
    }
}

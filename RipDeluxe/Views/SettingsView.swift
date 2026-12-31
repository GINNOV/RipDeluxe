import AppKit
import RipDeluxeCore
import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var copiedLabel: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Settings")
                    .font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }

            // Suite integration status
            GroupBox("Suite Apps") {
                VStack(alignment: .leading, spacing: 8) {
                    appStatusRow(name: "PixDeluxe", installed: SuiteHandoff.isPixDeluxeInstalled)
                    appStatusRow(name: "AuDeluxe", installed: SuiteHandoff.isAuDeluxeInstalled)
                }
                .padding(6)
            }

            // Headless MCP Server configuration
            GroupBox("MCP Server (--mcp-server)") {
                VStack(alignment: .leading, spacing: 10) {
                    Text(RipDeluxeMCPServer.codexCLICommand())
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))

                    HStack {
                        Button("Copy Codex Command") {
                            copyToClipboard(RipDeluxeMCPServer.codexCLICommand(), label: "Codex command copied")
                        }
                        Button("Copy JSON Config") {
                            copyToClipboard(RipDeluxeMCPServer.standardMCPConfigJSON(), label: "JSON config copied")
                        }
                        if let copiedLabel {
                            Text(copiedLabel)
                                .font(.caption)
                                .foregroundStyle(.green)
                        }
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(RipDeluxeMCPServer.toolSummaries, id: \.name) { tool in
                            HStack(alignment: .top, spacing: 8) {
                                Text(tool.name)
                                    .font(.caption.monospaced())
                                    .frame(width: 195, alignment: .leading)
                                Text(tool.summary)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(6)
            }
        }
        .padding(20)
        .frame(width: 580)
    }

    private func appStatusRow(name: String, installed: Bool) -> some View {
        HStack {
            Image(systemName: installed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(installed ? .green : .orange)
            Text(name)
                .font(.callout.weight(.medium))
            Spacer()
            Text(installed ? "Installed" : "Not found")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func copyToClipboard(_ text: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedLabel = label
    }
}

struct AboutView: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    }

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "memorychip")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(Color.accentColor)
            Text("RipDeluxe")
                .font(.title2.bold())
            Text("Version \(version)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Raw Amiga asset, planar graphics, palette, and Paula audio ripper.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Text("Copyright © 2026 GINNOV")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(28)
        .frame(width: 320)
    }
}

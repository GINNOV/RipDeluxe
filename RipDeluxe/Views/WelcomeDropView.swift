import SwiftUI

struct WelcomeDropView: View {
    @Environment(RipDeluxeState.self) private var state

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "memorychip")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(Color.accentColor)

            Text("RipDeluxe")
                .font(.system(size: 30, weight: .bold))

            Button {
                state.openPanel()
            } label: {
                Label("Open ADF, ROM, or Binary…", systemImage: "folder.badge.plus")
                    .font(.headline)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Button {
                state.loadPracticeDisk()
            } label: {
                Label("Try Practice Disk", systemImage: "sparkles")
                    .font(.callout.weight(.medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.large)

            if !state.recentURLs.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Recent")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)

                    ForEach(state.recentURLs, id: \.path) { url in
                        Button {
                            state.openURL(url)
                        } label: {
                            HStack {
                                Image(systemName: "doc")
                                    .foregroundStyle(.secondary)
                                Text(url.lastPathComponent)
                                    .lineLimit(1)
                                Spacer()
                                Text(url.deletingLastPathComponent().lastPathComponent)
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: 420)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

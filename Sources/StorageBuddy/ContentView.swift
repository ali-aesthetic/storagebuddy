import SwiftUI
import StorageBuddyKit

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            page(model.sidebar ?? .overview)
                .safeAreaInset(edge: .bottom) { BannerView() }
        }
        .toolbar {
            ToolbarItem {
                if model.isChecking {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Check Now", systemImage: "arrow.clockwise") { Task { await model.check() } }
                        .help("Check the disk again (Command-R)")
                }
            }
        }
        .task {
            SeedData.insertIfRequested(into: model)
            SelfTest.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model, openSettings: openSettings)
        }
    }

    private var sidebar: some View {
        @Bindable var model = model
        return List(SidebarItem.allCases, selection: $model.sidebar) { page in
            Label(page.title, systemImage: page.symbol)
                .badge(badge(for: page))
                .tag(page)
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 200)
    }

    private func badge(for page: SidebarItem) -> Text? {
        guard page == .cleanup, model.canFree >= Bytes.gb else { return nil }
        return Text(Bytes.format(model.canFree))
    }

    @ViewBuilder
    private func page(_ page: SidebarItem) -> some View {
        switch page {
        case .overview: OverviewPage()
        case .cleanup: CleanupPage()
        case .bigFiles: BigFilesPage()
        case .history: HistoryPage()
        }
    }
}

/// The message after a move or offload, at the bottom of the window.
struct BannerView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let banner = model.banner {
            HStack(spacing: Space.md) {
                Image(systemName: banner.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(banner.isError ? .orange : .green)
                Text(banner.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if banner.showsBinButton {
                    Button("Open \"to delete\"") { model.openBin() }
                }
                Button("Close", systemImage: "xmark") { model.banner = nil }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
            .padding(Space.md)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(Space.lg)
            .task(id: banner) {
                try? await Task.sleep(for: .seconds(12))
                if model.banner == banner { model.banner = nil }
            }
        }
    }
}

extension Level {
    /// Red, orange, or green, like the dots in the owner's audits.
    var color: Color {
        switch self {
        case .good: .green
        case .low: .orange
        case .critical: .red
        }
    }
}

/// A rounded panel for the Overview cards.
struct Card<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            content
        }
        .padding(Space.lg)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

extension URL {
    /// "~/Desktop/claude" for a file's folder.
    func shortFolder(home: URL) -> String {
        let folder = deletingLastPathComponent().path
        return folder.hasPrefix(home.path) ? "~" + folder.dropFirst(home.path.count) : folder
    }
}

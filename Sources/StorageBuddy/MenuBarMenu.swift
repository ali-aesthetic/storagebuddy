import SwiftUI
import StorageBuddyKit

/// The menu under the free-space number in the menu bar.
struct MenuBarMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let disk = model.disk {
            Text("\(Bytes.format(disk.free)) free of \(Bytes.format(disk.total)) · \(model.level.words)")
            if model.canFree > 0 {
                Text("Can clear \(Bytes.format(model.canFree))")
            }
        }
        Divider()
        Button("Open StorageBuddy") { show(.overview) }
        Button("Clean Up…") { show(.cleanup) }
        Button("Check Now") { Task { await model.check() } }
        Button("Open \"to delete\" Folder") { model.openBin() }
        Divider()
        Button("Quit StorageBuddy") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func show(_ page: SidebarItem) {
        model.sidebar = page
        openWindow(id: "main")
        NSApp.activate()
    }
}

/// The free-space number in the menu bar. Its own view, so only it redraws
/// when the number changes (not the whole app and its menus).
struct MenuBarLabel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Label(model.disk.map { "\(Bytes.wholeGB($0.free)) GB" } ?? "…",
              systemImage: model.level == .good ? "internaldrive" : "exclamationmark.triangle")
            .labelStyle(.titleAndIcon)
    }
}

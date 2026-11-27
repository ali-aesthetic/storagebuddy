import AppKit
import SwiftData
import SwiftUI
import StorageBuddyKit

// StorageBuddy
//   StorageBuddy                      the app
//   APP_STORE=<file> StorageBuddy     use another database (tests, experiments)
//   APP_SNAPSHOT=<dir> StorageBuddy   save a PNG of every sidebar page and Settings tab in light and dark mode, then quit
//   APP_SEED=1 StorageBuddy           sample disk numbers and history, no real disk reads (tools/snap.sh)
//   APP_HOME=<dir> StorageBuddy       treat <dir> as the home folder (the self-test's fake Mac)
//   StorageBuddy --selftest           run the self-test on a /tmp store and quit with 0 or 1 (tools/selftest.sh)
//   APP_ACCENT=<id> StorageBuddy      run with another accent from Theme.all (UI/Theme.swift)
//   APP_GRID=1 StorageBuddy           draw the 8 pt grid and the layout probes over the window

@main
struct StorageBuddyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel(container: Store.makeContainer())

    var body: some Scene {
        Window("StorageBuddy", id: "main") {
            ContentView()
                .environment(model)
                .themed()
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                .frame(minWidth: 760, minHeight: 480)
        }
        .modelContainer(model.container)
        .defaultSize(width: 1100, height: 720)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            ToolbarCommands()
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Storage") {
                Button("Check Now") { Task { await model.check() } }
                    .keyboardShortcut("r")
                Button("Find Big Files") {
                    model.sidebar = .bigFiles
                    Task { await model.findBigFiles() }
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                Button("Open \"to delete\" Folder") { model.openBin() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                Divider()
                ForEach(SidebarItem.allCases) { page in
                    Button(page.title) { model.sidebar = page }
                        .keyboardShortcut(KeyEquivalent(page.shortcut))
                }
            }
        }

        // Always on: MenuBarExtra(isInserted:) bound to @AppStorage spins the main menu at 100% CPU (macOS 26).
        MenuBarExtra {
            MenuBarMenu().environment(model)
        } label: {
            MenuBarLabel().environment(model)
        }

        Settings {
            SettingsView()
                .environment(model)
                .themed()
        }
        .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Started from a terminal, the process is not a foreground app yet.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    /// Closing the window keeps the menu bar item running.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// The self-test's result becomes the exit code, after a normal quit.
    func applicationWillTerminate(_ notification: Notification) {
        if SelfTest.requested { exit(SelfTest.exitCode) }
    }
}

/// Where the data lives: ~/Library/Application Support/StorageBuddy/StorageBuddy.store
enum Store {
    /// True when APP_STORE points somewhere else (tests, snapshots, seed data).
    static var isOverridden: Bool {
        !(ProcessInfo.processInfo.environment["APP_STORE"] ?? "").isEmpty
    }

    static var url: URL {
        if let path = ProcessInfo.processInfo.environment["APP_STORE"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        let dir = URL.applicationSupportDirectory.appending(path: "StorageBuddy", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "StorageBuddy.store")
    }

    static func makeContainer() -> ModelContainer {
        do {
            return try ModelContainer(for: Check.self, MoveRecord.self, configurations: ModelConfiguration(url: url))
        } catch {
            fatalError("Could not open the database at \(url.path): \(error)")
        }
    }
}

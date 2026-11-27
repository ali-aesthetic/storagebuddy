import SwiftUI
import StorageBuddyKit

/// The Settings window (Command-Comma). One tab per topic, at most about
/// six. Each tab is a grouped Form that sizes to its content, so the
/// window grows to fit and shows no scroll bar it does not need.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.settingsTab) {
            ForEach(SettingsTab.allCases) { tab in
                page(tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .noInitialFocus()
    }

    @ViewBuilder
    private func page(_ tab: SettingsTab) -> some View {
        Form {
            switch tab {
            case .general: GeneralSettings()
            case .appearance: AppearanceSettings()
            }
        }
        .formStyle(.grouped)
        .fitsContent()
        .frame(width: 520)
    }
}

/// The Settings tabs. Snapshot mode walks through every case.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, appearance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintpalette"
        }
    }
}

struct GeneralSettings: View {
    @AppStorage("moveToTrash") private var moveToTrash = false
    @AppStorage(GDrive.defaultsKey) private var drive = ""
    @State private var drives = GDrive.volumes()

    var body: some View {
        Section("Where cleaned things go") {
            Picker("Move to", selection: $moveToTrash) {
                Text("\"to delete\" folder on Desktop").tag(false)
                Text("The Trash").tag(true)
            }
            Text("Either way nothing is deleted. You empty it yourself.")
                .foregroundStyle(.secondary)
        }
        Section("External drive") {
            Picker("Drive", selection: $drive) {
                Text("First one plugged in").tag("")
                ForEach(drives, id: \.self) { Text($0).tag($0) }
            }
            Button("Refresh List") { drives = GDrive.volumes() }
        }
        Section("Menu bar") {
            Text("The free space shows in the menu bar while StorageBuddy runs. Quit it from that menu.")
                .foregroundStyle(.secondary)
        }
        Section("The \"to delete\" folder") {
            LabeledContent("Location", value: "Desktop › to delete")
            Text("StorageBuddy never deletes anything. It moves things here, and you empty it yourself.")
                .foregroundStyle(.secondary)
        }
    }
}

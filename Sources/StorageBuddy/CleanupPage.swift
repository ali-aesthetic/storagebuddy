import SwiftUI
import StorageBuddyKit

/// The usual space hogs with one button each. Nothing is deleted: "Move to
/// bin" puts it in the "to delete" folder, "Offload" keeps it in iCloud.
struct CleanupPage: View {
    @Environment(AppModel.self) private var model
    @State private var confirmAll = false

    private var safe: [DiskScan.Hog] { model.hogs.filter { $0.spec.action != .show } }
    private var yours: [DiskScan.Hog] { model.hogs.filter { $0.spec.action == .show } }

    var body: some View {
        List {
            Section {
                header
            }
            Section("Safe to clear") {
                ForEach(safe) { HogRow(hog: $0) }
            }
            Section("Look at these yourself") {
                ForEach(yours) { HogRow(hog: $0) }
            }
        }
        .listStyle(.inset)
        .navigationTitle("Clean Up")
        .overlay {
            if model.hogs.isEmpty {
                ProgressView("Checking…")
            }
        }
        .confirmationDialog("Clear \(Bytes.format(model.canFree)) now?", isPresented: $confirmAll) {
            Button("Clear All Safe Ones") { Task { await model.cleanAllSafe() } }
        } message: {
            Text("Caches and leftovers go to the \"to delete\" folder, and iCloud videos stay in iCloud only. Nothing is deleted.")
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Space.lg) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("You can clear \(Bytes.format(model.canFree))")
                    .font(.title2.bold())
                Text("Moved things wait in the \"to delete\" folder on your Desktop. You empty it when you're sure.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Clear All Safe Ones…") { confirmAll = true }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(model.canFree == 0 || !model.working.isEmpty)
        }
        .padding(.vertical, Space.sm)
    }
}

struct HogRow: View {
    @Environment(AppModel.self) private var model
    let hog: DiskScan.Hog

    private var isBusy: Bool { model.busyHogs.contains(hog.id) }
    private var isEmpty: Bool { hog.existing.isEmpty || hog.bytes == 0 }

    var body: some View {
        HStack(spacing: Space.md) {
            Image(systemName: hog.spec.symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(hog.spec.name).font(.headline)
                Text(isBusy ? "In use right now. Quit Claude's Cowork first, then check again." : hog.spec.why)
                    .font(.callout)
                    .foregroundStyle(isBusy ? .orange : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Space.lg)
            size
            button
                .frame(width: 128, alignment: .trailing)
        }
        .padding(.vertical, Space.sm)
    }

    private var size: some View {
        Group {
            if let bytes = hog.bytes {
                Text(Bytes.format(bytes))
                    .foregroundStyle(bytes >= Bytes.gb && hog.spec.action != .show ? .primary : .secondary)
            } else {
                Label("Locked", systemImage: "lock")
                    .foregroundStyle(.secondary)
                    .help("macOS won't let the app look inside. Open it in Finder instead.")
            }
        }
        .font(.title3.weight(.semibold))
        .monospacedDigit()
    }

    @ViewBuilder
    private var button: some View {
        if model.working.contains(hog.id) {
            ProgressView().controlSize(.small)
        } else {
            switch hog.spec.action {
            case .bin:
                Button("Move to Bin") { Task { await model.moveToBin(hog) } }
                    .disabled(isEmpty || isBusy)
            case .offload:
                Button("Offload") { Task { await model.offload(hog) } }
                    .disabled(isEmpty)
                    .help("Removes the Mac copy. The files stay in iCloud.")
            case .show where hog.id == "videowork":
                Button("Pick Projects") { model.sidebar = .bigFiles }
                    .help("Move finished projects to the drive")
            case .show:
                Button("Open") {
                    if hog.id == "bin" { model.openBin() } else { model.open(hog) }
                }
                .disabled(hog.existing.isEmpty && hog.id != "bin")
            }
        }
    }
}

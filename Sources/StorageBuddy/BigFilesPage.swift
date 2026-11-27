import SwiftUI
import StorageBuddyKit

/// Video project folders and every file over 300 MB, biggest first. Each can
/// go to the drive (copied and checked) or to the bin.
struct BigFilesPage: View {
    @Environment(AppModel.self) private var model
    @State private var pendingBin: DiskScan.BigFile?
    @State private var pendingDrive: DiskScan.BigFile?

    var body: some View {
        List {
            if model.hasFoundBigFiles || !model.bigFiles.isEmpty {
                Section { DriveStatus() }
            }
            if !model.projects.isEmpty {
                Section("Video projects") {
                    ForEach(model.projects) { row($0, isFolder: true) }
                }
            }
            if !model.bigFiles.isEmpty {
                Section("Files over 300 MB · \(Bytes.format(model.bigFiles.reduce(0) { $0 + $1.bytes })) in all") {
                    ForEach(model.bigFiles) { row($0, isFolder: false) }
                }
            }
        }
        .listStyle(.inset)
        .navigationTitle("Big Files")
        .overlay { overlay }
        .toolbar {
            ToolbarItem {
                Button("Look Again", systemImage: "magnifyingglass") { Task { await model.findBigFiles() } }
                    .disabled(model.isFindingBigFiles)
                    .help("Look for big files again (Shift-Command-F)")
            }
        }
        .task {
            if !model.hasFoundBigFiles { await model.findBigFiles() }
        }
        .confirmationDialog("Move \"\(pendingBin?.url.lastPathComponent ?? "")\" to the bin?",
                            isPresented: Binding(get: { pendingBin != nil }, set: { if !$0 { pendingBin = nil } }),
                            presenting: pendingBin) { item in
            Button("Move to Bin") { Task { await model.moveToBin(item) } }
        } message: { _ in
            Text("It goes to the \"to delete\" folder on your Desktop. You can put it back from History.")
        }
        .confirmationDialog("Move \"\(pendingDrive?.url.lastPathComponent ?? "")\" to the drive?",
                            isPresented: Binding(get: { pendingDrive != nil }, set: { if !$0 { pendingDrive = nil } }),
                            presenting: pendingDrive) { item in
            Button("Move to drive") { Task { await model.moveToGDrive(item) } }
        } message: { item in
            Text("""
                Copies \(Bytes.format(item.bytes)) (about \(model.copyMinutes(item.bytes)) min), checks every file, \
                then puts the Mac copy in "to delete". Close any app using it first.
                """)
        }
    }

    @ViewBuilder
    private var overlay: some View {
        if model.isFindingBigFiles && model.bigFiles.isEmpty && model.projects.isEmpty {
            VStack(spacing: Space.md) {
                ProgressView()
                Text("Looking through your files…").font(.headline)
                Text("About 2 minutes.").foregroundStyle(.secondary)
            }
        } else if model.bigFiles.isEmpty && model.projects.isEmpty && model.hasFoundBigFiles {
            ContentUnavailableView("No Big Files", systemImage: "checkmark.circle",
                                   description: Text("Nothing over 300 MB outside the system folders."))
        }
    }

    private func row(_ item: DiskScan.BigFile, isFolder: Bool) -> some View {
        HStack(spacing: Space.md) {
            Image(systemName: isFolder ? "folder.fill" : symbol(for: item.url))
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.url.lastPathComponent).font(.headline).lineLimit(1).truncationMode(.middle)
                Text("\(item.url.shortFolder(home: model.home)) · changed \(item.modified, format: .relative(presentation: .named))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            Spacer(minLength: Space.lg)
            Text(Bytes.format(item.bytes))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            Button("Show in Finder", systemImage: "folder") { model.reveal(item.url) }
                .labelStyle(.iconOnly)
                .help("Show in Finder")
            if model.working.contains(item.url.path) {
                HStack(spacing: Space.sm) {
                    ProgressView().controlSize(.small)
                    Text("Moving…").foregroundStyle(.secondary)
                }
                .frame(width: 200, alignment: .trailing)
            } else {
                HStack(spacing: Space.sm) {
                    Button("To drive") { pendingDrive = item }
                        .disabled(model.gDrive == nil)
                        .help(model.gDrive == nil ? "Plug in a drive first" : "Copy, check, then clear from the Mac")
                    Button("To Bin") { pendingBin = item }
                }
                .frame(width: 200, alignment: .trailing)
            }
        }
        .padding(.vertical, Space.xs)
        .contextMenu {
            Button("Show in Finder") { model.reveal(item.url) }
            Button("Move to drive…") { pendingDrive = item }
                .disabled(model.gDrive == nil)
            Button("Move to Bin…") { pendingBin = item }
        }
    }

    private func symbol(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "mov", "mp4", "m4v", "mxf", "avi", "mkv": "film"
        case "zip", "xip", "dmg", "tar", "gz", "pkg": "doc.zipper"
        case "wav", "mp3", "aif", "aiff", "m4a": "waveform"
        case "jpg", "jpeg", "png", "heic", "raw", "arw", "psd": "photo"
        default: "doc"
        }
    }
}

/// Whether the drive is plugged in, at the top of Big Files.
private struct DriveStatus: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Space.md) {
            Image(systemName: model.gDrive == nil ? "externaldrive.badge.xmark" : "externaldrive.fill.badge.checkmark")
                .font(.title2)
                .foregroundStyle(model.gDrive == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.green))
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                if let drive = model.gDrive {
                    Text("Drive plugged in · \(Bytes.format(drive.free)) free").font(.headline)
                    Text("Moves go to \"\(GDrive.folder)\" on the drive, in the same folders as on your Mac.")
                        .foregroundStyle(.secondary)
                } else {
                    Text("No drive plugged in").font(.headline)
                    Text("Plug it in (USB-C reader, not the hub) to move projects off the Mac.")
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Check Again") { Task { await model.check() } }
        }
        .padding(.vertical, Space.xs)
    }
}

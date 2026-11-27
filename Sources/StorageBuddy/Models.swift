import AppKit
import Foundation
import SwiftData
import StorageBuddyKit

/// One storage check, saved for the History chart and "days until full".
@Model
final class Check {
    var date: Date = Date.now
    var free: Int64 = 0
    var total: Int64 = 0
    var swap: Int64 = 0

    init(date: Date = .now, free: Int64, total: Int64, swap: Int64) {
        self.date = date
        self.free = free
        self.total = total
        self.swap = swap
    }
}

/// Something the app moved into the "to delete" folder, so it can go back.
@Model
final class MoveRecord {
    var date: Date = Date.now
    var name: String = ""
    var fromPath: String = ""
    var toPath: String = ""
    var bytes: Int64 = 0
    var isPutBack: Bool = false
    /// Where the checked copy lives on the drive, for drive moves.
    var gDrivePath: String?

    init(name: String, from: URL, to: URL, bytes: Int64) {
        self.name = name
        self.fromPath = from.path
        self.toPath = to.path
        self.bytes = bytes
    }
}

/// The sidebar pages. Snapshot mode walks through every case.
enum SidebarItem: String, CaseIterable, Identifiable {
    case overview, cleanup, bigFiles, history

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .cleanup: "Clean Up"
        case .bigFiles: "Big Files"
        case .history: "History"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "internaldrive"
        case .cleanup: "sparkles"
        case .bigFiles: "doc.badge.ellipsis"
        case .history: "chart.xyaxis.line"
        }
    }

    var shortcut: Character {
        switch self {
        case .overview: "1"
        case .cleanup: "2"
        case .bigFiles: "3"
        case .history: "4"
        }
    }
}

/// App-wide state that menus, toolbars, and views share.
@Observable
final class AppModel {
    let container: ModelContainer
    var sidebar: SidebarItem? = .overview
    /// Settings reopens on the last tab. Test and snapshot runs leave it alone.
    var settingsTab: SettingsTab = SettingsTab(rawValue: UserDefaults.standard.string(forKey: "settings.tab") ?? "") ?? .general {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(settingsTab.rawValue, forKey: "settings.tab") } }
    }

    /// APP_HOME points the self-test at a fake home folder in /tmp.
    let home: URL = ProcessInfo.processInfo.environment["APP_HOME"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.homeDirectoryForCurrentUser
    /// Sample numbers instead of the real disk (snapshots).
    let usesSample = ProcessInfo.processInfo.environment["APP_SEED"] == "1"

    var disk: DiskScan.Disk?
    var swap: Int64 = 0
    var gDrive: DiskScan.Disk?
    var hogs: [DiskScan.Hog] = []
    var breakdown: [DiskScan.Slice] = []
    /// Hogs whose program is running right now (the Cowork computer).
    var busyHogs: Set<String> = []
    var bigFiles: [DiskScan.BigFile] = []
    /// Project folders in VideoWork and Desktop/claude/videos.
    var projects: [DiskScan.BigFile] = []
    var lastChecked: Date?
    var isChecking = false
    var isFindingBigFiles = false
    var hasFoundBigFiles = false
    /// Hog ids and file paths being moved right now.
    var working: Set<String> = []
    /// The banner at the bottom of the window.
    var banner: Banner?

    struct Banner: Equatable {
        var text: String
        var showsBinButton = false
        var isError = false
    }

    init(container: ModelContainer) {
        self.container = container
        if usesSample { loadSample() }
        startTimer()
    }

    // MARK: Numbers the pages show

    var level: Level { Level.of(free: disk?.free ?? 0) }

    /// What the "safe" buttons would give back now.
    var canFree: Int64 {
        hogs.filter { $0.spec.action != .show && !busyHogs.contains($0.id) }.reduce(0) { $0 + ($1.bytes ?? 0) }
    }

    /// Already moved out, waiting for you to empty the bin and the Trash.
    var waiting: Int64 {
        hogs.filter { $0.id == "bin" || $0.id == "trash" }.reduce(0) { $0 + ($1.bytes ?? 0) }
    }

    func daysUntilFull() -> Double? {
        guard let disk else { return nil }
        let checks = (try? container.mainContext.fetch(FetchDescriptor<Check>())) ?? []
        return Trend.daysUntilFull(checks.map { .init(date: $0.date, free: $0.free) }, free: disk.free)
    }

    // MARK: Checking

    /// Free space, swap, the drive, and every hog. A few seconds.
    func check() async {
        guard !usesSample, !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        let home = home
        let specs = Catalog.hogs
        let result = await Task.detached {
            (DiskScan.disk(), DiskScan.swapBytes(), GDrive.space(), DiskScan.hogs(home: home),
             Set(specs.compactMap { spec in spec.busyPattern.flatMap { DiskScan.isRunning($0) ? spec.id : nil } }))
        }.value
        (disk, swap, gDrive, hogs, busyHogs) = result
        lastChecked = .now
        saveCheck()
        if let used = disk?.used {
            breakdown = await Task.detached { DiskScan.breakdown(home: home, used: used) }.value
        }
    }

    /// Just free space and swap, for the menu bar between full checks.
    func quickCheck() async {
        guard !usesSample else { return }
        let (newDisk, newSwap) = await Task.detached { (DiskScan.disk(), DiskScan.swapBytes()) }.value
        disk = newDisk
        swap = newSwap
        saveCheck()
    }

    func findBigFiles() async {
        guard !usesSample, !isFindingBigFiles else { return }
        isFindingBigFiles = true
        defer { isFindingBigFiles = false }
        let home = home
        (projects, bigFiles) = await Task.detached {
            let projects = DiskScan.projects(home: home)
            // A file inside a listed project moves with its project.
            let files = DiskScan.bigFiles(home: home).filter { file in
                !projects.contains { file.url.path.hasPrefix($0.url.path + "/") }
            }
            return (projects, files)
        }.value
        hasFoundBigFiles = true
    }

    /// One saved check per hour is enough for the trend.
    private func saveCheck() {
        guard let disk, disk.total > 0 else { return }
        let context = container.mainContext
        var recent = FetchDescriptor<Check>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        recent.fetchLimit = 1
        if let last = try? context.fetch(recent).first, Date.now.timeIntervalSince(last.date) < 3_600 {
            last.free = disk.free
            last.swap = swap
        } else {
            context.insert(Check(free: disk.free, total: disk.total, swap: swap))
        }
        try? context.save()
    }

    /// Checks again every 10 minutes while the app runs (the menu bar stays fresh).
    func startTimer() {
        guard !usesSample, !SelfTest.requested else { return }
        Task {
            await check()
            while true {
                try? await Task.sleep(for: .seconds(600))
                await quickCheck()
            }
        }
    }

    // MARK: Cleaning (nothing is deleted)

    /// Setting: send moved things to the macOS Trash instead of the "to delete" folder.
    var movesToTrash: Bool { UserDefaults.standard.bool(forKey: "moveToTrash") }
    var binName: String { movesToTrash ? "the Trash" : "the \"to delete\" folder" }

    func moveToBin(_ hog: DiskScan.Hog) async {
        guard hog.spec.action == .bin, !hog.existing.isEmpty, !working.contains(hog.id) else { return }
        working.insert(hog.id)
        defer { working.remove(hog.id) }
        let folder = Bin.folder(home: home).appending(path: hog.spec.name, directoryHint: .isDirectory)
        let sources = hog.existing
        let trash = movesToTrash
        let sizes = await Task.detached { sources.map { DiskScan.sizeOnDisk($0) ?? 0 } }.value
        do {
            let moves = try await Task.detached { try Bin.move(sources, into: folder, toTrash: trash) }.value
            for (index, move) in moves.enumerated() {
                container.mainContext.insert(MoveRecord(name: hog.spec.name, from: move.from, to: move.to, bytes: sizes[index]))
            }
            try? container.mainContext.save()
            banner = Banner(text: "Moved \(hog.spec.name) (\(Bytes.format(hog.bytes ?? 0))) to \(binName). Empty it to get the space back.",
                            showsBinButton: true)
        } catch {
            banner = Banner(text: "Couldn't move \(hog.spec.name): \(error.localizedDescription)", isError: true)
        }
        await check()
    }

    func moveToBin(_ file: DiskScan.BigFile) async {
        let key = file.url.path
        guard !working.contains(key) else { return }
        working.insert(key)
        defer { working.remove(key) }
        let folder = Bin.folder(home: home)
        let source = file.url
        let trash = movesToTrash
        do {
            let moves = try await Task.detached { try Bin.move([source], into: folder, toTrash: trash) }.value
            if let move = moves.first {
                container.mainContext.insert(MoveRecord(name: source.lastPathComponent, from: move.from, to: move.to, bytes: file.bytes))
                try? container.mainContext.save()
            }
            bigFiles.removeAll { $0.url == source }
            projects.removeAll { $0.url == source }
            banner = Banner(text: "Moved \(source.lastPathComponent) to \(binName).", showsBinButton: true)
        } catch {
            banner = Banner(text: "Couldn't move \(source.lastPathComponent): \(error.localizedDescription)", isError: true)
        }
        await check()
    }

    func offload(_ hog: DiskScan.Hog) async {
        guard hog.spec.action == .offload, !working.contains(hog.id) else { return }
        working.insert(hog.id)
        defer { working.remove(hog.id) }
        let folders = hog.existing
        let count = await Task.detached { folders.reduce(0) { $0 + DiskScan.offload($1) } }.value
        banner = Banner(text: count > 0
            ? "Offloaded \(count) files from \(hog.spec.name). They're still in iCloud."
            : "Nothing to offload in \(hog.spec.name). It's already in iCloud only.")
        await check()
    }

    /// Every safe hog at once: bin moves and the iCloud offload.
    func cleanAllSafe() async {
        for hog in hogs where (hog.bytes ?? 0) > 0 && !busyHogs.contains(hog.id) {
            switch hog.spec.action {
            case .bin: await moveToBin(hog)
            case .offload: await offload(hog)
            case .show: break
            }
        }
    }

    /// Copies a file or project folder to the drive, checks every file,
    /// then moves the Mac copy into the bin. If anything fails, the Mac copy
    /// stays exactly where it was.
    func moveToGDrive(_ item: DiskScan.BigFile) async {
        let key = item.url.path
        guard !working.contains(key) else { return }
        working.insert(key)
        defer { working.remove(key) }
        let source = item.url
        let name = source.lastPathComponent
        let target = GDrive.destination(for: source, home: home)
        let folder = Bin.folder(home: home).appending(path: "on drive", directoryHint: .isDirectory)
        do {
            let moves = try await Task.detached {
                try GDrive.copy(source, bytes: item.bytes, to: target)
                return try Bin.move([source], into: folder)
            }.value
            if let move = moves.first {
                let record = MoveRecord(name: name, from: move.from, to: move.to, bytes: item.bytes)
                record.gDrivePath = target.path
                container.mainContext.insert(record)
                try? container.mainContext.save()
            }
            bigFiles.removeAll { $0.url == source }
            projects.removeAll { $0.url == source }
            banner = Banner(text: "\(name) is on the drive, checked file by file. The Mac copy is in \"to delete\": empty it to get \(Bytes.format(item.bytes)) back.",
                            showsBinButton: true)
        } catch {
            banner = Banner(text: "Couldn't move \(name) to the drive. \(error.localizedDescription)", isError: true)
        }
        await check()
    }

    /// Rough copy time at the drive's tested speed (about 150 MB/s on a
    /// USB-C reader).
    func copyMinutes(_ bytes: Int64) -> Int {
        max(1, Int((Double(bytes) / 150_000_000 / 60).rounded(.up)))
    }

    func putBack(_ record: MoveRecord) {
        do {
            try Bin.putBack(URL(fileURLWithPath: record.toPath), to: URL(fileURLWithPath: record.fromPath))
            record.isPutBack = true
            try? container.mainContext.save()
            banner = Banner(text: "Put \(record.name) back where it was.")
        } catch Bin.PutBackError.occupied {
            banner = Banner(text: "\(record.name) was made again in its old place, so the old copy stays in the bin.", isError: true)
        } catch Bin.PutBackError.gone {
            banner = Banner(text: "\(record.name) is no longer in the bin (it was emptied).", isError: true)
        } catch {
            banner = Banner(text: "Couldn't put \(record.name) back: \(error.localizedDescription)", isError: true)
        }
        Task { await check() }
    }

    // MARK: Finder

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openBin() {
        let root = home.appending(path: Catalog.binRoot, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        NSWorkspace.shared.open(root)
    }

    func open(_ hog: DiskScan.Hog) {
        if let first = hog.existing.first { NSWorkspace.shared.open(first) }
    }
}

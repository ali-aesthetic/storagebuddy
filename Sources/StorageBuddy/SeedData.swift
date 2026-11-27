import Foundation
import SwiftData
import StorageBuddyKit

/// Sample data for snapshots: APP_SEED=1 with APP_STORE in /tmp shows a Mac
/// like the owner's on a busy week (12 GB free) without reading the real disk.
@MainActor
enum SeedData {
    static func insertIfRequested(into model: AppModel) {
        guard ProcessInfo.processInfo.environment["APP_SEED"] == "1" else { return }
        guard Store.isOverridden else {
            print("APP_SEED ignored: APP_STORE must be a file in /tmp")
            return
        }
        let context = model.container.mainContext
        guard ((try? context.fetchCount(FetchDescriptor<Check>())) ?? 0) == 0 else { return }
        // Ten days of checks, losing about 2 GB a day, with one cleanup in the middle.
        let free: [Double] = [31, 29, 27, 26, 23, 41, 38, 35, 31, 27, 24, 21, 18, 15, 12]
        for (index, gb) in free.enumerated() {
            let date = Date.now.addingTimeInterval(Double(index - free.count + 1) * 16 * 3_600)
            context.insert(Check(date: date, free: Int64(gb * 1e9), total: 245 * Bytes.gb, swap: 4_400_000_000))
        }
        let home = model.home
        let moves: [(String, String, Double, Bool)] = [
            ("Claude Cowork computer", "Library/Application Support/Claude/vm_bundles", 11, false),
            ("App caches", "Library/Caches/Google", 2.8, false),
            ("hazel_v01_master.mov", "VideoWork/hazel-grace/07_renders/hazel_v01_master.mov", 0.9, true),
            ("cherry car", "Desktop/claude/videos/cherry car", 2.4, false),
        ]
        for (index, move) in moves.enumerated() {
            let from = home.appending(path: move.1)
            let record = MoveRecord(name: move.0, from: from,
                                    to: Bin.folder(home: home).appending(path: from.lastPathComponent),
                                    bytes: Int64(move.2 * 1e9))
            record.date = Date.now.addingTimeInterval(Double(-index - 2) * 86_400)
            record.isPutBack = move.3
            if move.0 == "cherry car" { record.gDrivePath = GDrive.destination(for: from, home: home).path }
            context.insert(record)
        }
        try? context.save()
    }
}

extension AppModel {
    /// Numbers for snapshots, shaped like a real audit of this Mac.
    func loadSample() {
        disk = DiskScan.Disk(total: 245 * Bytes.gb, free: 12 * Bytes.gb)
        swap = 4_400_000_000
        gDrive = DiskScan.Disk(total: 6_000 * Bytes.gb, free: 5_130 * Bytes.gb)
        lastChecked = .now.addingTimeInterval(-120)
        let sizes: [String: Double] = ["cowork": 11, "caches": 3.1, "toolcache": 4.9, "xcode": 5.7, "media": 4.8,
                                       "videowork": 9.4, "downloads": 1.2, "simulators": 11, "bin": 0.1, "trash": 2.3]
        hogs = Catalog.hogs.map { spec in
            DiskScan.Hog(spec: spec, bytes: sizes[spec.id].map { Int64($0 * 1e9) },
                        existing: spec.paths.map { home.appending(path: $0) })
        }
        busyHogs = []
        breakdown = [("System and other", 74), ("App data", 52), ("Apps", 31), ("Movies", 28), ("Photos", 17),
                     ("Documents", 10), ("Downloads", 9), ("Desktop", 6), ("Music", 4)]
            .map { DiskScan.Slice(name: $0.0, bytes: Int64($0.1 * 1e9)) }
        let files: [(String, Double, Double)] = [
            ("VideoWork/hazel-grace/01_footage/C6501.MP4", 3.4, 2),
            ("Desktop/media/Shockey (latest)/life after life.mp4", 3.1, 40),
            ("Desktop/claude/videos/INSTAGRAM/C8595.MP4", 2.2, 9),
            ("Downloads/Xcode_26_beta.xip", 1.6, 70),
            ("VideoWork/tools/ACE-Step-1.5/checkpoints/model.safetensors", 1.4, 6),
            ("Desktop/claude/projects/hermes-agent-main/node_modules.zip", 0.6, 120),
        ]
        bigFiles = files.map { file in
            DiskScan.BigFile(url: home.appending(path: file.0), bytes: Int64(file.1 * 1e9),
                            modified: .now.addingTimeInterval(-file.2 * 86_400))
        }
        projects = [("VideoWork/hazel-grace", 6.1, 2), ("VideoWork/tools", 7.1, 6), ("Desktop/claude/videos/INSTAGRAM", 3.8, 9),
                    ("VideoWork/miband9", 1.9, 25), ("Desktop/claude/videos/new age", 1.2, 31)].map { folder in
            DiskScan.BigFile(url: home.appending(path: folder.0), bytes: Int64(folder.1 * 1e9),
                             modified: .now.addingTimeInterval(-folder.2 * 86_400))
        }
        bigFiles.removeAll { $0.url.path.contains("VideoWork/") || $0.url.path.contains("videos/INSTAGRAM") }
        hasFoundBigFiles = true
    }
}

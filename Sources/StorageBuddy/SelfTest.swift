import AppKit
import SwiftData
import StorageBuddyKit

/// Self-test for agents: runs the app's real functions on a test store and a
/// fake home folder in /tmp, prints PASS or FAIL per check, and quits with 0 or 1.
///   APP_HOME=/tmp/StorageBuddy-home APP_STORE=/tmp/StorageBuddy-self.store StorageBuddy --selftest
/// (tools/selftest.sh does this.) Add a check for every story with logic.
@MainActor
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    /// Read by AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0

    static func runIfRequested(model: AppModel) {
        guard requested else { return }
        // Print each line at once, so a crash keeps the lines before it.
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden, model.home.path.hasPrefix("/tmp") || model.home.path.hasPrefix("/private/tmp") else {
            print("SELFTEST refused: set APP_STORE and APP_HOME to /tmp")
            finish(code: 1)
            return
        }
        Task {
            let files = FileManager.default
            let context = model.container.mainContext
            func moves() -> [MoveRecord] { (try? context.fetch(FetchDescriptor<MoveRecord>())) ?? [] }

            // A fake Mac: a 2 MB Google cache and a big video.
            let cache = model.home.appending(path: "Library/Caches/Google")
            try? files.createDirectory(at: cache, withIntermediateDirectories: true)
            try? Data(count: 2_000_000).write(to: cache.appending(path: "blob.bin"))

            await model.check()
            check("the check reads the real disk", (model.disk?.total ?? 0) > 0 && (model.disk?.free ?? 0) > 0)
            check("swap is read", model.swap >= 0)
            check("a check is saved for History", ((try? context.fetchCount(FetchDescriptor<Check>())) ?? 0) == 1)
            let caches = model.hogs.first { $0.id == "caches" }
            check("the cache hog is found with its size", (caches?.bytes ?? 0) >= 2_000_000,
                  "\(caches?.bytes ?? -1) bytes")
            check("missing hogs show zero", model.hogs.first { $0.id == "xcode" }?.bytes == 0)

            if let caches {
                await model.moveToBin(caches)
                let bin = Bin.folder(home: model.home).appending(path: "App caches/Google/blob.bin")
                check("Move to Bin leaves nothing behind", !files.fileExists(atPath: cache.path))
                check("the cache is in the \"to delete\" folder", files.fileExists(atPath: bin.path))
                check("the move is recorded", moves().count == 1)
                if let record = moves().first {
                    model.putBack(record)
                    check("Put Back restores it", files.fileExists(atPath: cache.appending(path: "blob.bin").path))
                    check("the record says put back", record.isPutBack)
                    model.putBack(record)
                    check("a second Put Back is refused, nothing lost",
                          model.banner?.isError == true && files.fileExists(atPath: cache.path))
                }
            }

            // A pretend drive in /tmp (APP_GDRIVE) and a finished project.
            let project = model.home.appending(path: "VideoWork/demo")
            try? files.createDirectory(at: project.appending(path: "renders"), withIntermediateDirectories: true)
            try? Data(count: 3_000_000).write(to: project.appending(path: "clip.mov"))
            try? Data(count: 1_000_000).write(to: project.appending(path: "renders/final.mp4"))
            await model.findBigFiles()
            check("the pretend drive is seen", model.gDrive != nil)
            let found = (DiskScan.projects(home: model.home, minBytes: 1).first { $0.url.lastPathComponent == "demo" })
            check("the project folder is listed", found != nil)
            if let found {
                await model.moveToGDrive(found)
                let onDrive = GDrive.destination(for: project, home: model.home)
                check("the project is copied to the drive",
                      files.fileExists(atPath: onDrive.appending(path: "renders/final.mp4").path))
                check("the copy is checked complete", GDrive.check(Bin.folder(home: model.home).appending(path: "on drive/demo"),
                                                                    against: onDrive) == 0)
                check("the Mac copy waits in \"to delete\", not deleted",
                      !files.fileExists(atPath: project.path)
                      && files.fileExists(atPath: Bin.folder(home: model.home).appending(path: "on drive/demo/clip.mov").path))
                check("the drive move is recorded", moves().contains { $0.gDrivePath == onDrive.path })
            }
            let unplugged = URL(fileURLWithPath: "/tmp/StorageBuddy-no-drive-\(UUID().uuidString)")
            let keep = model.home.appending(path: "keep.mov")
            try? Data(count: 10).write(to: keep)
            let refused = (try? GDrive.copy(keep, bytes: 10, to: unplugged.appending(path: "x"), root: unplugged)) == nil
            check("an unplugged drive is refused, file untouched", refused && files.fileExists(atPath: keep.path))

            check("free space levels", Level.of(free: 10 * Bytes.gb) == .critical && Level.of(free: 40 * Bytes.gb) == .good)

            print(failures == 0 ? "SELFTEST PASS \(count) checks" : "SELFTEST FAIL \(failures) of \(count) checks")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    /// Quits through NSApp.terminate, never exit(), and closes sheets first:
    /// an open sheet refuses terminate, and the run would wait forever.
    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}

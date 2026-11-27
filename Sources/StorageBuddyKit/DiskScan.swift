import Darwin
import Foundation

/// Reads the disk. Every function blocks, so call them off the main thread
/// (Task.detached). Nothing here moves or deletes.
public enum DiskScan {
    public struct Disk: Sendable, Equatable {
        public let total: Int64
        public let free: Int64
        public var used: Int64 { total - free }
        public init(total: Int64, free: Int64) {
            self.total = total
            self.free = free
        }
    }

    public struct Hog: Sendable, Identifiable {
        public let spec: HogSpec
        /// nil when macOS blocked reading it (Trash without Full Disk Access).
        public let bytes: Int64?
        public let existing: [URL]
        public var id: String { spec.id }
        public init(spec: HogSpec, bytes: Int64?, existing: [URL]) {
            self.spec = spec
            self.bytes = bytes
            self.existing = existing
        }
    }

    public struct BigFile: Sendable, Identifiable, Hashable {
        public let url: URL
        public let bytes: Int64
        public let modified: Date
        public var id: URL { url }
        public init(url: URL, bytes: Int64, modified: Date) {
            self.url = url
            self.bytes = bytes
            self.modified = modified
        }
    }

    /// The startup disk. "Free" is real free space, like `df` (not counting
    /// space macOS might purge later).
    public static func disk() -> Disk {
        let values = try? URL(fileURLWithPath: "/System/Volumes/Data")
            .resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey])
        return Disk(total: Int64(values?.volumeTotalCapacity ?? 0), free: Int64(values?.volumeAvailableCapacity ?? 0))
    }

    /// Disk space macOS uses as extra memory. With 8 GB of RAM it grows to several GB.
    public static func swapBytes() -> Int64 {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return 0 }
        return Int64(usage.xsu_used)
    }

    /// A mounted volume by name, like the drive.
    public static func volume(named name: String) -> Disk? {
        let url = URL(fileURLWithPath: "/Volumes/\(name)")
        guard let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey]),
              let total = values.volumeTotalCapacity else { return nil }
        return Disk(total: Int64(total), free: Int64(values.volumeAvailableCapacity ?? 0))
    }

    public static func hogs(home: URL, specs: [HogSpec] = Catalog.hogs) -> [Hog] {
        specs.map { spec in
            let urls = spec.paths.map { home.appending(path: $0) }
                .filter { FileManager.default.fileExists(atPath: $0.path) }
            var total: Int64 = 0
            var blocked = false
            for url in urls {
                if let size = sizeOnDisk(url) { total += size } else { blocked = true }
            }
            return Hog(spec: spec, bytes: blocked && total == 0 ? nil : total, existing: urls)
        }
    }

    /// Space a file or folder takes on disk (`du -sk`). iCloud files that are
    /// offloaded count as zero. nil when macOS blocks reading it.
    public static func sizeOnDisk(_ url: URL) -> Int64? {
        let (out, status) = run("/usr/bin/du", ["-sk", url.path])
        guard let kb = Int64(out.split(separator: "\t").first ?? "") else { return nil }
        // du still prints a total when some subfolders were blocked; a zero
        // with an error means the whole folder was blocked.
        if status != 0 && kb == 0 { return nil }
        return kb * 1024
    }

    public struct Slice: Sendable, Identifiable {
        public let name: String
        public let bytes: Int64
        public var id: String { name }
        public init(name: String, bytes: Int64) { self.name = name; self.bytes = bytes }
    }

    /// Where the used space goes: the main folders, with the rest as "System and other".
    public static func breakdown(home: URL, used: Int64) -> [Slice] {
        let places: [(String, URL)] = [
            ("Apps", URL(fileURLWithPath: "/Applications")),
            ("Movies", home.appending(path: "Movies")),
            ("Photos", home.appending(path: "Pictures")),
            ("Music", home.appending(path: "Music")),
            ("Documents", home.appending(path: "Documents")),
            ("Downloads", home.appending(path: "Downloads")),
            ("Desktop", home.appending(path: "Desktop")),
            ("App data", home.appending(path: "Library")),
        ]
        var slices = places.compactMap { name, url -> Slice? in
            guard let bytes = sizeOnDisk(url), bytes > 0 else { return nil }
            return Slice(name: name, bytes: bytes)
        }
        let known = slices.reduce(0) { $0 + $1.bytes }
        slices.append(Slice(name: "System and other", bytes: max(used - known, 0)))
        return slices.sorted { $0.bytes > $1.bytes }
    }

    /// Files over `minBytes` in the home folder, biggest first. Skips Library
    /// (the hog list covers it), the Trash, and the bin. About 1 to 2 minutes.
    public static func bigFiles(home: URL, minBytes: Int64 = 300_000_000) -> [BigFile] {
        let (out, _) = run("/usr/bin/find", [
            home.path, "-xdev",
            "(", "-path", home.appending(path: "Library").path, "-o", "-path", home.appending(path: ".Trash").path, ")",
            "-prune", "-o", "-type", "f", "-size", "+\(minBytes / 1_000_000)M", "-print",
        ])
        return out.split(separator: "\n").compactMap { line -> BigFile? in
            let url = URL(fileURLWithPath: String(line))
            guard !Bin.contains(url, home: home),
                  let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .contentModificationDateKey]),
                  let size = values.totalFileAllocatedSize, Int64(size) >= minBytes else { return nil }
            return BigFile(url: url, bytes: Int64(size), modified: values.contentModificationDate ?? .distantPast)
        }
        .sorted { $0.bytes > $1.bytes }
    }

    /// True while a matching process runs (pgrep -f).
    public static func isRunning(_ pattern: String) -> Bool {
        run("/usr/bin/pgrep", ["-f", pattern]).status == 0
    }

    /// Removes the Mac copy of every iCloud file under `folder`. The files
    /// stay in iCloud and download again when opened. Returns files offloaded.
    @discardableResult
    public static func offload(_ folder: URL) -> Int {
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return 0 }
        var count = 0
        for case let url as URL in files where (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
            if run("/usr/bin/brctl", ["evict", url.path]).status == 0 { count += 1 }
        }
        return count
    }

    @discardableResult
    static func run(_ tool: String, _ arguments: [String]) -> (out: String, status: Int32) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return ("", -1) }
        // Read before waiting, or a full pipe blocks the tool forever.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (String(decoding: data, as: UTF8.self), process.terminationStatus)
    }
}

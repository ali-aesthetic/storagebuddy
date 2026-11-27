import Foundation

/// Your external drive. Moving there is: copy, check every file, then put
/// the Mac copy in the "to delete" folder. Nothing is deleted.
public enum GDrive {
    /// The folder on the drive that holds everything moved off the Mac.
    public static let folder = "StorageBuddy"
    public static let defaultsKey = "externalDrive"

    /// Names of the plugged-in drives (not the Mac's own disk).
    public static func volumes() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: "/Volumes")) ?? []
        return names.filter { name in
            guard !name.hasPrefix(".") else { return false }
            let url = URL(fileURLWithPath: "/Volumes/\(name)")
            return (try? url.resourceValues(forKeys: [.volumeIsInternalKey]))?.volumeIsInternal == false
                && (try? url.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal == true
        }.sorted()
    }

    /// The chosen drive, or the first one plugged in.
    public static var volumeName: String? {
        let chosen = UserDefaults.standard.string(forKey: defaultsKey) ?? ""
        let all = volumes()
        if !chosen.isEmpty, all.contains(chosen) { return chosen }
        return all.first
    }

    /// The drive's root, or APP_GDRIVE for the self-test's pretend drive.
    public static var root: URL {
        if let path = ProcessInfo.processInfo.environment["APP_GDRIVE"], !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return URL(fileURLWithPath: "/Volumes/\(volumeName ?? "none")", isDirectory: true)
    }

    public static func space(root: URL = root) -> DiskScan.Disk? {
        guard let values = try? root.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey]),
              let total = values.volumeTotalCapacity,
              FileManager.default.fileExists(atPath: root.path) else { return nil }
        return DiskScan.Disk(total: Int64(total), free: Int64(values.volumeAvailableCapacity ?? 0))
    }

    /// Keeps the Mac's folder layout: ~/VideoWork/cherry ->
    /// <drive>/StorageBuddy/VideoWork/cherry.
    public static func destination(for source: URL, home: URL, root: URL = root) -> URL {
        let base = root.appending(path: folder, directoryHint: .isDirectory)
        let homePath = home.standardizedFileURL.path + "/"
        let path = source.standardizedFileURL.path
        let relative = path.hasPrefix(homePath) ? String(path.dropFirst(homePath.count)) : source.lastPathComponent
        return base.appending(path: relative)
    }

    public enum CopyError: Error, LocalizedError {
        case notPluggedIn, noRoom(need: Int64, free: Int64), copyFailed, checkFailed(missing: Int)

        public var errorDescription: String? {
            switch self {
            case .notPluggedIn: "No external drive is plugged in."
            case .noRoom(let need, let free): "The drive needs \(Bytes.format(need)) but has \(Bytes.format(free)) free."
            case .copyFailed: "The copy stopped. Was the drive unplugged? The Mac copy is untouched."
            case .checkFailed(let missing): "\(missing) files didn't copy right. The Mac copy is untouched."
            }
        }
    }

    /// Copies a file or folder to `destination` with rsync (times kept, no
    /// permissions: the drive is exFAT), then checks every file arrived at
    /// full size. Throws before anything on the Mac changes.
    public static func copy(_ source: URL, bytes: Int64, to destination: URL, root: URL = root) throws {
        guard let space = space(root: root) else { throw CopyError.notPluggedIn }
        guard space.free > bytes + 1_000_000_000 else { throw CopyError.noRoom(need: bytes, free: space.free) }
        let files = FileManager.default
        let isFolder = (try? source.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        try files.createDirectory(at: isFolder ? destination : destination.deletingLastPathComponent(),
                                  withIntermediateDirectories: true)
        let arguments = isFolder ? ["-rt", source.path + "/", destination.path + "/"] : ["-t", source.path, destination.path]
        guard DiskScan.run("/usr/bin/rsync", arguments).status == 0 else { throw CopyError.copyFailed }
        let missing = check(source, against: destination)
        guard missing == 0 else { throw CopyError.checkFailed(missing: missing) }
    }

    /// How many regular files in `source` are missing at `destination` or
    /// have a different size. Zero means the copy is complete.
    public static func check(_ source: URL, against destination: URL) -> Int {
        func size(_ url: URL) -> Int? { (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize }
        let isFolder = (try? source.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        guard isFolder else { return size(source) == size(destination) && size(destination) != nil ? 0 : 1 }
        guard let walk = FileManager.default.enumerator(at: source, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) else { return 1 }
        var missing = 0
        let base = source.standardizedFileURL.path + "/"
        for case let url as URL in walk where (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
            let relative = String(url.standardizedFileURL.path.dropFirst(base.count))
            if size(url) != size(destination.appending(path: relative)) { missing += 1 }
        }
        return missing
    }
}

extension DiskScan {
    /// Folders that usually hold video projects. Their subfolders are listed
    /// as projects that can move to the external drive.
    public static let projectRoots = ["VideoWork", "Desktop/claude/videos"]

    /// Project folders over `minBytes`, biggest first, with the newest change
    /// inside each one (so a finished project is easy to spot).
    public static func projects(home: URL, minBytes: Int64 = 200_000_000) -> [BigFile] {
        let files = FileManager.default
        return projectRoots.flatMap { root -> [URL] in
            let folder = home.appending(path: root, directoryHint: .isDirectory)
            let children = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey],
                                                           options: [.skipsHiddenFiles])) ?? []
            return children.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
        }
        .compactMap { folder -> BigFile? in
            guard let bytes = sizeOnDisk(folder), bytes >= minBytes else { return nil }
            return BigFile(url: folder, bytes: bytes, modified: newestChange(in: folder))
        }
        .sorted { $0.bytes > $1.bytes }
    }

    static func newestChange(in folder: URL) -> Date {
        var newest = Date.distantPast
        let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.contentModificationDateKey],
                                                  options: [.skipsHiddenFiles])
        while let url = walk?.nextObject() as? URL {
            if let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate, date > newest {
                newest = date
            }
        }
        return newest
    }
}

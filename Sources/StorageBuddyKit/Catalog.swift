import Foundation

/// What a cleanup button does. Nothing here deletes: "bin" moves the folder
/// into the `to delete` folder, which you empty yourself.
public enum HogAction: String, Sendable {
    /// Move into the bin. Safe: the app or macOS rebuilds it.
    case bin
    /// Remove the Mac copy of iCloud files. They stay in iCloud.
    case offload
    /// Only show it, with advice. You decide by hand.
    case show
}

/// One of the usual space hogs on this Mac, found over many storage audits.
public struct HogSpec: Sendable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let symbol: String
    /// One plain-words line: what it is and whether it is safe.
    public let why: String
    /// Paths relative to the home folder.
    public let paths: [String]
    public let action: HogAction
    /// A process that must not be running while it moves (pgrep -f pattern).
    public let busyPattern: String?

    public init(id: String, name: String, symbol: String, why: String, paths: [String],
                action: HogAction, busyPattern: String? = nil) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.why = why
        self.paths = paths
        self.action = action
        self.busyPattern = busyPattern
    }
}

public enum Catalog {
    /// The bin, inside the iCloud-synced Desktop. ".nosync" keeps iCloud from
    /// uploading what is in it.
    public static let binRoot = "Desktop/to delete"

    public static let hogs: [HogSpec] = [
        HogSpec(id: "cowork", name: "Claude Cowork computer", symbol: "shippingbox",
                why: "The hidden mini-computer Cowork runs in. Claude rebuilds it next time you use Cowork.",
                paths: ["Library/Application Support/Claude/vm_bundles"], action: .bin,
                busyPattern: "com.apple.Virtualization.VirtualMachine"),
        HogSpec(id: "caches", name: "App caches", symbol: "archivebox",
                why: "Spotify, Chrome, npm and Claude updater leftovers. Apps make new ones as needed.",
                paths: ["Library/Caches/com.spotify.client", "Library/Caches/Google", ".npm/_cacache",
                        "Library/Application Support/Google/GoogleUpdater/crx_cache",
                        "Library/Caches/com.anthropic.claudefordesktop.ShipIt"],
                action: .bin),
        HogSpec(id: "toolcache", name: "AI tool downloads", symbol: "cpu",
                why: "Python and AI tool downloads (uv, Hugging Face). They download again if a tool needs them.",
                paths: [".cache"], action: .bin),
        HogSpec(id: "xcode", name: "Xcode iPhone files", symbol: "iphone",
                why: "Xcode copies these every time you plug in your iPhone. Safe to clear.",
                paths: ["Library/Developer/Xcode/iOS DeviceSupport"], action: .bin),
        HogSpec(id: "videowork", name: "Video projects", symbol: "film",
                why: "Your editing projects. Move finished ones to your external drive from Big Files.",
                paths: ["VideoWork"], action: .show),
        HogSpec(id: "downloads", name: "Downloads", symbol: "arrow.down.circle",
                why: "Old downloads pile up. Sort them in Finder.",
                paths: ["Downloads"], action: .show),
        HogSpec(id: "simulators", name: "iPhone Simulators", symbol: "apps.iphone",
                why: "You need these for app building, so they stay.",
                paths: ["Library/Developer/CoreSimulator"], action: .show),
        HogSpec(id: "bin", name: "The \"to delete\" folder", symbol: "trash.square",
                why: "Things already moved out. The space comes back when you empty it.",
                paths: [binRoot], action: .show),
        HogSpec(id: "trash", name: "Trash", symbol: "trash",
                why: "Empty it in Finder to get this space back.",
                paths: [".Trash"], action: .show),
    ]

    public static func spec(_ id: String) -> HogSpec? { hogs.first { $0.id == id } }
}

/// Where moved things go: ~/Desktop/to delete/<date> StorageBuddy.nosync/<hog>/<name>.
public enum Bin {
    public static func folder(home: URL, date: Date = .now) -> URL {
        let day = date.formatted(.iso8601.year().month().day())
        return home.appending(path: Catalog.binRoot, directoryHint: .isDirectory)
            .appending(path: "\(day) StorageBuddy.nosync", directoryHint: .isDirectory)
    }

    /// A free path for `source` inside `folder`: "name", then "name 2", "name 3".
    public static func destination(for source: URL, in folder: URL, exists: (URL) -> Bool) -> URL {
        let name = source.lastPathComponent
        var candidate = folder.appending(path: name)
        var n = 2
        while exists(candidate) {
            let ext = source.pathExtension
            let base = ext.isEmpty ? name : String(name.dropLast(ext.count + 1))
            candidate = folder.appending(path: ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        return candidate
    }

    /// True when `url` sits inside the bin, so big-file results skip it.
    public static func contains(_ url: URL, home: URL) -> Bool {
        url.path.hasPrefix(home.appending(path: Catalog.binRoot).path + "/")
    }
}

extension Bin {
    /// Moves each source into `folder` (created if needed) and returns where
    /// each one went. Stops at the first failure; earlier moves stay done.
    /// With `toTrash`, items go to the macOS Trash instead (still not deleted).
    public static func move(_ sources: [URL], into folder: URL, toTrash: Bool = false) throws -> [(from: URL, to: URL)] {
        let files = FileManager.default
        var done: [(URL, URL)] = []
        if toTrash {
            for source in sources {
                var result: NSURL?
                try files.trashItem(at: source, resultingItemURL: &result)
                done.append((source, (result as URL?) ?? source))
            }
            return done
        }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        for source in sources {
            let target = destination(for: source, in: folder) { files.fileExists(atPath: $0.path) }
            try files.moveItem(at: source, to: target)
            done.append((source, target))
        }
        return done
    }

    public enum PutBackError: Error { case gone, occupied }

    /// Moves a binned item back where it was. Refuses when the original
    /// place is taken again (an app rebuilt its cache) or the item is gone.
    public static func putBack(_ binned: URL, to original: URL) throws {
        let files = FileManager.default
        guard files.fileExists(atPath: binned.path) else { throw PutBackError.gone }
        guard !files.fileExists(atPath: original.path) else { throw PutBackError.occupied }
        try files.createDirectory(at: original.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.moveItem(at: binned, to: original)
    }
}

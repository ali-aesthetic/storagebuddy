import Foundation

/// Rules for numbers on screen: sizes, the red/orange/green level, and the
/// "days until full" trend. No SwiftUI, so tests run without the app.
public enum Bytes {
    public static let gb: Int64 = 1_000_000_000

    /// "12 GB", "4.6 GB", "850 MB". Same units as Finder (powers of 1000).
    public static func format(_ bytes: Int64) -> String {
        let value = Double(bytes)
        if value >= 1_000 * Double(gb) { return String(format: "%.1f TB", value / 1e12) }
        if value >= 10 * Double(gb) { return "\(Int((value / Double(gb)).rounded())) GB" }
        if value >= Double(gb) { return String(format: "%.1f GB", value / Double(gb)) }
        let mb = value / 1_000_000
        if mb >= 1 { return "\(Int(mb.rounded())) MB" }
        return bytes > 0 ? "< 1 MB" : "0 MB"
    }

    /// Whole gigabytes, for the menu bar: "12".
    public static func wholeGB(_ bytes: Int64) -> Int {
        Int((Double(bytes) / Double(gb)).rounded())
    }
}

/// How worried to be about free space.
public enum Level: String, Sendable, CaseIterable {
    case good, low, critical

    /// Under 15 GB the Mac gets slow (swap needs room); under 30 GB a single
    /// video project fills it.
    public static func of(free: Int64) -> Level {
        if free < 15 * Bytes.gb { return .critical }
        if free < 30 * Bytes.gb { return .low }
        return .good
    }

    public var words: String {
        switch self {
        case .good: "Plenty of room"
        case .low: "Getting full"
        case .critical: "Almost full"
        }
    }
}

/// Free space over time, from the checks the app saved.
public enum Trend {
    public struct Point: Sendable {
        public let date: Date
        public let free: Int64
        public init(date: Date, free: Int64) {
            self.date = date
            self.free = free
        }
    }

    /// Bytes lost per day over the last `window` days (a straight-line fit),
    /// counted from the last cleanup, so a cleanup does not hide the pace.
    /// nil when there are fewer than two checks at least 6 hours apart.
    public static func lossPerDay(_ points: [Point], now: Date = .now, window: Double = 14) -> Double? {
        var recent = points.filter { now.timeIntervalSince($0.date) <= window * 86_400 }
            .sorted { $0.date < $1.date }
        if let cleanup = recent.indices.dropFirst().last(where: { recent[$0].free - recent[$0 - 1].free > Bytes.gb }) {
            recent = Array(recent[cleanup...])
        }
        guard let first = recent.first, let last = recent.last,
              last.date.timeIntervalSince(first.date) >= 6 * 3_600 else { return nil }
        let xs = recent.map { $0.date.timeIntervalSince(first.date) / 86_400 }
        let ys = recent.map { Double($0.free) }
        let mx = xs.reduce(0, +) / Double(xs.count)
        let my = ys.reduce(0, +) / Double(ys.count)
        var top = 0.0, bottom = 0.0
        for (x, y) in zip(xs, ys) {
            top += (x - mx) * (y - my)
            bottom += (x - mx) * (x - mx)
        }
        guard bottom > 0 else { return nil }
        return -top / bottom
    }

    /// Days until free space hits zero at the current pace, or nil when it
    /// is not shrinking (or there is not enough history yet).
    public static func daysUntilFull(_ points: [Point], free: Int64, now: Date = .now) -> Double? {
        guard let loss = lossPerDay(points, now: now), loss > 0 else { return nil }
        return Double(free) / loss
    }
}

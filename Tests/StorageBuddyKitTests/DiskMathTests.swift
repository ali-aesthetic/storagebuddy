import Foundation
import Testing
@testable import StorageBuddyKit

@Test("Sizes read like Finder", arguments: [
    (Int64(12_400_000_000), "12 GB"),
    (Int64(4_560_000_000), "4.6 GB"),
    (Int64(850_000_000), "850 MB"),
    (Int64(0), "0 MB"),
    (Int64(5_130_000_000_000), "5.1 TB"),
])
func formats(_ bytes: Int64, expected: String) {
    #expect(Bytes.format(bytes) == expected)
}

@Test("Free space levels")
func levels() {
    #expect(Level.of(free: 10 * Bytes.gb) == .critical)
    #expect(Level.of(free: 20 * Bytes.gb) == .low)
    #expect(Level.of(free: 40 * Bytes.gb) == .good)
}

@Test("Days until full from a shrinking trend")
func trend() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    // Lost 2 GB a day for 4 days, now at 20 GB: about 10 days left.
    let points = (0...4).map { day in
        Trend.Point(date: now.addingTimeInterval(Double(day - 4) * 86_400), free: (28 - 2 * Int64(day)) * Bytes.gb)
    }
    let days = Trend.daysUntilFull(points, free: 20 * Bytes.gb, now: now)
    #expect(days.map { abs($0 - 10) < 0.01 } == true)
}

@Test("No trend without enough history, or when space grows")
func noTrend() {
    let now = Date.now
    #expect(Trend.daysUntilFull([.init(date: now, free: Bytes.gb)], free: Bytes.gb, now: now) == nil)
    let growing = [Trend.Point(date: now.addingTimeInterval(-86_400), free: 10 * Bytes.gb),
                   Trend.Point(date: now, free: 20 * Bytes.gb)]
    #expect(Trend.daysUntilFull(growing, free: 20 * Bytes.gb, now: now) == nil)
}

@Test("Bin paths never overwrite")
func binPaths() {
    let folder = URL(fileURLWithPath: "/tmp/bin")
    let taken: Set<String> = ["/tmp/bin/clip.mov", "/tmp/bin/clip 2.mov"]
    let dest = Bin.destination(for: URL(fileURLWithPath: "/x/clip.mov"), in: folder) { taken.contains($0.path) }
    #expect(dest.path == "/tmp/bin/clip 3.mov")
    let home = URL(fileURLWithPath: "/Users/a")
    #expect(Bin.contains(URL(fileURLWithPath: "/Users/a/Desktop/to delete/x.mov"), home: home))
    #expect(!Bin.contains(URL(fileURLWithPath: "/Users/a/Desktop/x.mov"), home: home))
    #expect(Bin.folder(home: home).path.hasSuffix("StorageBuddy.nosync"))
}

@Test("A cleanup restarts the pace")
func cleanupResetsTrend() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    // 30 -> 20 GB, cleanup back to 40, then 3 GB a day down to 31.
    let gb: [Int64] = [30, 25, 20, 40, 37, 34, 31]
    let points = gb.enumerated().map { day, free in
        Trend.Point(date: now.addingTimeInterval(Double(day - gb.count + 1) * 86_400), free: free * Bytes.gb)
    }
    let loss = Trend.lossPerDay(points, now: now) ?? 0
    #expect(abs(loss - 3 * Double(Bytes.gb)) < 1e6)
}

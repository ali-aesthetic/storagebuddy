import SwiftUI
import Charts
import StorageBuddyKit

/// One glance: how much is free, what the disk is full of, and what to do.
struct OverviewPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            if let disk = model.disk {
                VStack(alignment: .leading, spacing: Space.xxl) {
                    hero(disk)
                    UsageBar(disk: disk, canFree: model.canFree, waiting: model.waiting)
                        .gridProbe("bar", area: "overview")
                    if !model.breakdown.isEmpty {
                        TypeChart(slices: model.breakdown)
                            .gridProbe("chart", area: "overview")
                    }
                    cards(disk)
                        .gridProbe("cards", area: "overview")
                    topHogs
                }
                .padding(Space.margin)
                .frame(maxWidth: 900, alignment: .leading)
                .gridArea("overview")
            } else {
                ProgressView("Checking your disk…")
                    .frame(maxWidth: .infinity, minHeight: 400)
            }
        }
        .navigationTitle("Overview")
    }

    private func hero(_ disk: DiskScan.Disk) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Text(Bytes.format(disk.free))
                    .font(.system(size: 56, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("free of \(Bytes.format(disk.total))")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            Label(model.level.words, systemImage: "circle.fill")
                .font(.headline)
                .foregroundStyle(model.level.color)
            if let checked = model.lastChecked {
                Text("Checked \(checked, format: .relative(presentation: .named))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .gridProbe("hero", area: "overview")
    }

    private func cards(_ disk: DiskScan.Disk) -> some View {
        Grid(horizontalSpacing: Space.md, verticalSpacing: Space.md) {
            GridRow {
                Card(title: "Can clear now", symbol: "sparkles") {
                    Text(Bytes.format(model.canFree)).font(.title.bold()).monospacedDigit()
                    Button("Clean Up…") { model.sidebar = .cleanup }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.canFree == 0)
                }
                Card(title: "Days until full", symbol: "calendar") {
                    if let days = model.daysUntilFull() {
                        Text(days < 1 ? "Today" : "About \(Int(days.rounded())) days")
                            .font(.title.bold())
                            .foregroundStyle(days < 7 ? .red : .primary)
                        Text("At this week's pace.").foregroundStyle(.secondary)
                    } else {
                        Text("Not filling up").font(.title.bold())
                        Text("Needs a few checks to learn your pace.").foregroundStyle(.secondary)
                    }
                }
            }
            GridRow {
                Card(title: "Extra memory on disk", symbol: "memorychip") {
                    Text(Bytes.format(model.swap)).font(.title.bold()).monospacedDigit()
                    Text(model.swap > 3 * Bytes.gb
                         ? "Your 8 GB of RAM spills onto the disk. Restart the Mac to clear it."
                         : "Fine. Restart once a week to keep it low.")
                        .foregroundStyle(.secondary)
                }
                Card(title: "External drive", symbol: "externaldrive") {
                    if let drive = model.gDrive {
                        Text("\(Bytes.format(drive.free)) free").font(.title.bold()).monospacedDigit()
                        Text("Plugged in. Move finished videos here.").foregroundStyle(.secondary)
                    } else {
                        Text("Not plugged in").font(.title.bold())
                        Text("Plug it in to move videos off the Mac.").foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var topHogs: some View {
        let big: [DiskScan.Hog] = model.hogs.filter { ($0.bytes ?? 0) >= 500_000_000 }
        let top = Array(big.sorted { ($0.bytes ?? 0) > ($1.bytes ?? 0) }.prefix(5))
        return VStack(alignment: .leading, spacing: Space.sm) {
            Text("Biggest space users").font(.headline)
            ForEach(top) { hog in
                HStack(spacing: Space.md) {
                    Image(systemName: hog.spec.symbol)
                        .frame(width: 24)
                        .foregroundStyle(.tint)
                    Text(hog.spec.name)
                    Spacer()
                    Text(Bytes.format(hog.bytes ?? 0))
                        .monospacedDigit()
                        .foregroundStyle(hog.spec.action == .show ? .secondary : .primary)
                }
                .padding(.vertical, Space.xs)
                Divider()
            }
        }
        .gridProbe("top", area: "overview")
    }
}

/// The disk as one bar: other files, what can be cleared, what waits in the
/// bin and Trash, and free space.
struct UsageBar: View {
    let disk: DiskScan.Disk
    let canFree: Int64
    let waiting: Int64

    private struct Part: Identifiable {
        let name: String
        let bytes: Int64
        let color: Color
        var id: String { name }
    }

    private var parts: [Part] {
        let other = max(disk.used - canFree - waiting, 0)
        return [Part(name: "Apps, system and your files", bytes: other, color: Color.secondary.opacity(0.5)),
                Part(name: "Can clear", bytes: canFree, color: .orange),
                Part(name: "In the bin and Trash", bytes: waiting, color: .yellow),
                Part(name: "Free", bytes: disk.free, color: Level.of(free: disk.free).color)]
    }

    private func width(_ part: Part, of total: CGFloat) -> CGFloat {
        let share = Double(part.bytes) / Double(max(disk.total, 1))
        return max(total * share - 2, 4)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(parts.filter { $0.bytes > 0 }) { part in
                        Rectangle()
                            .fill(part.color)
                            .frame(width: width(part, of: proxy.size.width))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .frame(height: 28)
            HStack(spacing: Space.lg) {
                ForEach(parts) { part in
                    HStack(spacing: Space.xs) {
                        Circle().fill(part.color).frame(width: 8, height: 8)
                        Text(part.name).foregroundStyle(.secondary)
                        Text(Bytes.format(part.bytes)).monospacedDigit()
                    }
                    .font(.callout)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}


/// A donut of where the used space goes, with sizes beside it.
struct TypeChart: View {
    let slices: [DiskScan.Slice]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("What fills your Mac").font(.headline)
            HStack(spacing: Space.xxl) {
                Chart(slices) { slice in
                    SectorMark(angle: .value("Size", slice.bytes), innerRadius: .ratio(0.6), angularInset: 1.5)
                        .foregroundStyle(by: .value("Type", slice.name))
                        .cornerRadius(3)
                }
                .chartLegend(.hidden)
                .frame(width: 180, height: 180)
                VStack(alignment: .leading, spacing: Space.xs) {
                    ForEach(slices) { slice in
                        HStack {
                            Text(slice.name)
                            Spacer()
                            Text(Bytes.format(slice.bytes)).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: 320)
                    }
                }
                Spacer()
            }
        }
    }
}

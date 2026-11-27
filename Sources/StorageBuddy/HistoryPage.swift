import Charts
import SwiftData
import SwiftUI
import StorageBuddyKit

/// Free space over time, and everything the app moved, with a way back.
struct HistoryPage: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Check.date) private var checks: [Check]
    @Query(sort: \MoveRecord.date, order: .reverse) private var moves: [MoveRecord]

    var body: some View {
        List {
            Section("Free space") {
                chart
                    .frame(height: 220)
                    .padding(.vertical, Space.sm)
            }
            Section("Moved to the \"to delete\" folder") {
                if moves.isEmpty {
                    Text("Nothing moved yet.").foregroundStyle(.secondary)
                }
                ForEach(moves) { move in
                    row(move)
                }
            }
        }
        .listStyle(.inset)
        .navigationTitle("History")
    }

    @ViewBuilder
    private var chart: some View {
        if checks.count < 2 {
            ContentUnavailableView("Not Enough Checks Yet", systemImage: "chart.xyaxis.line",
                                   description: Text("The app checks every 10 minutes while it runs. Come back tomorrow."))
        } else {
            Chart {
                ForEach(checks) { check in
                    AreaMark(x: .value("Date", check.date), y: .value("Free GB", Double(check.free) / 1e9))
                        .foregroundStyle(.tint.opacity(0.15))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Date", check.date), y: .value("Free GB", Double(check.free) / 1e9))
                        .foregroundStyle(.tint)
                        .interpolationMethod(.monotone)
                }
                RuleMark(y: .value("Danger", 15))
                    .foregroundStyle(.red.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("Under 15 GB the Mac gets slow").font(.caption).foregroundStyle(.red)
                    }
            }
            .chartYAxisLabel("GB free")
            .chartYScale(domain: 0...max(50, (checks.map { Double($0.free) / 1e9 }.max() ?? 0) + 5))
        }
    }

    private func row(_ move: MoveRecord) -> some View {
        HStack(spacing: Space.md) {
            Image(systemName: move.isPutBack ? "arrow.uturn.backward.circle"
                  : move.gDrivePath == nil ? "tray.and.arrow.down" : "externaldrive.fill")
                .foregroundStyle(move.isPutBack ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(move.gDrivePath == nil ? move.name : "\(move.name) · copy on drive").font(.headline)
                Text("\(move.date, format: .dateTime.day().month().hour().minute()) · from \(URL(fileURLWithPath: move.fromPath).shortFolder(home: model.home))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            Spacer()
            Text(Bytes.format(move.bytes)).monospacedDigit()
            if move.isPutBack {
                Text("Put back").foregroundStyle(.secondary).frame(width: 96, alignment: .trailing)
            } else {
                Button("Put Back") { model.putBack(move) }
                    .frame(width: 96, alignment: .trailing)
                    .disabled(!FileManager.default.fileExists(atPath: move.toPath) && !model.usesSample)
            }
        }
        .padding(.vertical, Space.xs)
    }
}

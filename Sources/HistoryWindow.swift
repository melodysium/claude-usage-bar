import AppKit
import Charts
import SwiftUI

/// One bar / table row: spend for a day or a month.
struct HistoryPoint: Identifiable {
    let start: Date
    let cost: Double
    var id: Date { start }
}

enum HistoryRange: String, CaseIterable, Identifiable {
    case daily = "Daily", monthly = "Monthly"
    var id: String { rawValue }
}

/// Turns a scan summary into the points to show. Days and months with no usage are included as $0,
/// so the chart's time axis has no gaps.
enum HistoryPoints {
    static let dailyCount = 30
    static let monthlyMaxCount = 12

    static func daily(_ summary: UsageSummary, now: Date, calendar: Calendar) -> [HistoryPoint] {
        let today = calendar.startOfDay(for: now)
        return (0..<dailyCount).reversed().compactMap { back in
            calendar.date(byAdding: .day, value: -back, to: today)
        }.map { HistoryPoint(start: $0, cost: summary.daily[$0] ?? 0) }
    }

    /// From the first month with usage (at most `monthlyMaxCount` months back) up to this month.
    static func monthly(_ summary: UsageSummary, now: Date, calendar: Calendar) -> [HistoryPoint] {
        let totals = summary.monthly(calendar: calendar)
        let thisMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now))!
        let limit = calendar.date(byAdding: .month, value: -(monthlyMaxCount - 1), to: thisMonth)!
        let first = max(totals.keys.min() ?? thisMonth, limit)
        var points: [HistoryPoint] = []
        var month = first
        while month <= thisMonth {
            points.append(HistoryPoint(start: month, cost: totals[month] ?? 0))
            month = calendar.date(byAdding: .month, value: 1, to: month)!
        }
        return points
    }
}

final class HistoryModel: ObservableObject {
    @Published var summary: UsageSummary?
    @Published var range: HistoryRange = .daily
    /// Bumped when settings change, so amounts re-render with or without cents.
    @Published private var settingsVersion = 0

    init() {
        NotificationCenter.default.addObserver(forName: Settings.changed, object: nil, queue: .main) { [weak self] _ in
            self?.settingsVersion += 1
        }
    }

    var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone.autoupdatingCurrent
        return c
    }

    var points: [HistoryPoint] {
        guard let summary = summary else { return [] }
        let now = summary.updated
        switch range {
        case .daily: return HistoryPoints.daily(summary, now: now, calendar: calendar)
        case .monthly: return HistoryPoints.monthly(summary, now: now, calendar: calendar)
        }
    }
}

private struct HistoryView: View {
    @ObservedObject var model: HistoryModel

    private var unit: Calendar.Component { model.range == .daily ? .day : .month }

    private func label(_ date: Date) -> String {
        switch model.range {
        case .daily: return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        case .monthly: return date.formatted(.dateTime.month(.wide).year())
        }
    }

    var body: some View {
        let points = model.points
        VStack(alignment: .leading, spacing: 12) {
            Picker("Show", selection: $model.range) {
                ForEach(HistoryRange.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if model.summary == nil {
                Text("Calculating…").foregroundColor(.secondary)
                Spacer()
            } else {
                Chart(points) { point in
                    BarMark(x: .value(model.range == .daily ? "Day" : "Month", point.start, unit: unit),
                            y: .value("Estimated spend", point.cost))
                }
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine()
                        AxisValueLabel { if let v = value.as(Double.self) { Text(Format.dollars(v, cents: false)) } }
                    }
                }
                .frame(height: 200)

                HStack {
                    Text(model.range == .daily ? "Last \(points.count) days" : "Last \(points.count) month\(points.count == 1 ? "" : "s")")
                        .fontWeight(.semibold)
                    Spacer()
                    Text("Total \(Format.dollars(points.reduce(0) { $0 + $1.cost }))").fontWeight(.semibold)
                }
                Divider()
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(points.reversed()) { point in
                            HStack {
                                Text(label(point.start))
                                Spacer()
                                Text(Format.dollars(point.cost))
                                    .monospacedDigit()
                                    .foregroundColor(point.cost == 0 ? .secondary : .primary)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
                Text("Estimated from Claude Code logs on this Mac. History only goes back as far as those logs do.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
        }
        .padding(16)
        .frame(minWidth: 420, minHeight: 440)
    }
}

final class HistoryWindowController: NSObject {
    private var window: NSWindow?
    private let model = HistoryModel()

    /// Called after every scan, so an open panel stays current.
    func update(_ summary: UsageSummary?) { model.summary = summary }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 600),
                             styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Claude Usage History"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: HistoryView(model: model))
            w.center()
            window = w
        }
        bringToFront()
        window?.makeKeyAndOrderFront(nil)
    }
}

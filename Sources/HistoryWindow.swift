import AppKit
import Charts
import SwiftUI

final class HistoryModel: ObservableObject {
    @Published var summary: UsageSummary?
    @Published var range: HistoryRange = .daily   // reset to daily whenever the window is opened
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
        summary.map { HistoryPoints.points(range, $0, calendar: calendar) } ?? []
    }
}

private struct HistoryView: View {
    @ObservedObject var model: HistoryModel

    private var unit: Calendar.Component {
        switch model.range {
        case .hourly: return .hour
        case .daily: return .day
        case .monthly: return .month
        }
    }

    private func label(_ date: Date) -> String {
        switch model.range {
        case .hourly: return date.formatted(.dateTime.weekday(.abbreviated).hour())
        case .daily: return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        case .monthly: return date.formatted(.dateTime.month(.wide).year())
        }
    }

    private func summaryTitle(_ count: Int) -> String {
        switch model.range {
        case .hourly: return "Last \(count) hours"
        case .daily: return "Last \(count) days"
        case .monthly: return "Last \(count) month\(count == 1 ? "" : "s")"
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
                    BarMark(x: .value(model.range.rawValue, point.start, unit: unit),
                            y: .value("Estimated spend", point.cost))
                }
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine()
                        AxisValueLabel { if let v = value.as(Double.self) { Text(Format.dollars(v, centsBelow: 0)) } }
                    }
                }
                .frame(height: 200)

                HStack {
                    Text(summaryTitle(points.count))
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
        if window?.isVisible != true { model.range = .daily }   // open on Daily, but don't yank an open window back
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

import AppKit
import Charts
import SwiftUI

final class HistoryModel: ObservableObject {
    /// Nil while loading, and again after the window closes so none of it stays in memory.
    @Published var history: UsageHistory?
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
        history.map { HistoryPoints.points(range, $0, calendar: calendar) } ?? []
    }
}

private struct HistoryView: View {
    @ObservedObject var model: HistoryModel
    var reload: () -> Void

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

    private var updatedText: String {
        model.history.map { DateFormatter.localizedString(from: $0.updated, dateStyle: .none, timeStyle: .short) } ?? ""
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

            if model.history == nil {
                Text("Reading your logs…").foregroundColor(.secondary)
                Spacer()
            } else if model.history?.logsFolderFound == false {
                Text("No Claude Code logs found at \(Settings.logsFolder.path)").foregroundColor(.secondary)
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
                HStack(alignment: .firstTextBaseline) {
                    Text("Estimated from Claude Code logs on this Mac, as of \(updatedText). "
                         + "History only goes back as far as those logs do.")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("Reload", action: reload)
                }
            }
        }
        .padding(16)
        .frame(minWidth: 420, minHeight: 440)
    }
}

final class HistoryWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let model = HistoryModel()
    /// Set by the app: starts a background read of the logs and later calls `update`.
    var requestReload: (() -> Void)?

    func update(_ history: UsageHistory) { if window?.isVisible == true { model.history = history } }

    func show() {
        if window?.isVisible != true {
            model.range = .daily   // open on Daily, but don't yank an already-open window back
            model.history = nil
            requestReload?()
        }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 600),
                             styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Claude Usage History"
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.contentView = NSHostingView(rootView: HistoryView(model: model, reload: { [weak self] in
                self?.model.history = nil
                self?.requestReload?()
            }))
            w.center()
            window = w
        }
        bringToFront()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { model.history = nil }   // free the totals
}

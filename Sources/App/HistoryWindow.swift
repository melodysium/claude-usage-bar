import AppKit
import Charts
import SwiftUI

final class HistoryModel: ObservableObject {
    /// Nil while loading, and again after the window closes so none of it stays in memory.
    @Published var history: UsageHistory?
    @Published var range: HistoryRange = .daily   // reset to daily whenever the window is opened
    private let store: ConfigStore
    /// Bumped when the config changes, so the month's budget coloring re-renders.
    @Published private var configVersion = 0

    init(store: ConfigStore) {
        self.store = store
        NotificationCenter.default.addObserver(forName: ConfigStore.changed, object: nil, queue: .main) { [weak self] _ in
            self?.configVersion += 1
        }
    }

    /// The monthly budget, or nil when none is set (the month tab then draws plain bars).
    var monthlyBudget: Double? { store.current.settings.budgets.monthly }

    var calendar: Calendar {
        Periods.calendar(timeZone: .autoupdatingCurrent)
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
        case .daily, .thisMonth: return .day
        case .monthly: return .month
        }
    }

    private func label(_ date: Date) -> String {
        switch model.range {
        case .hourly: return date.formatted(.dateTime.weekday(.abbreviated).hour())
        case .daily, .thisMonth: return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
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
        case .thisMonth: return "This month so far"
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
            } else if model.range == .thisMonth, let history = model.history {
                MonthToDateView(days: Budget.monthDays(daily: history.daily, limit: model.monthlyBudget,
                                                       now: history.updated, calendar: model.calendar),
                                limit: model.monthlyBudget,
                                length: Budget.daysInMonth(of: history.updated, calendar: model.calendar),
                                updatedText: updatedText, reload: reload)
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
                    Text("Total \(Format.dollars(points.reduce(0) { $0 + $1.cost }, centsBelow: Format.historyCents))").fontWeight(.semibold)
                }
                Divider()
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(points.reversed()) { point in
                            HStack {
                                Text(label(point.start))
                                Spacer()
                                Text(Format.dollars(point.cost, centsBelow: Format.historyCents))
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

extension BudgetColor {
    func color(dark: Bool, muted: Bool = false) -> Color {
        Color(hue: hue, saturation: saturation * (muted ? 0.45 : 1), brightness: brightness * (dark ? 1 : 0.8))
    }
}

/// Spend so far this month as a staircase: each day is a bar from the running total before it to the total after it,
/// joined to the next day by a flat line, with today's budget outlined and, while the month is within its limit,
/// a dashed line showing the path that ends exactly at the limit.
private struct MonthToDateView: View {
    let days: [Budget.Day]
    /// The monthly budget, or nil when none is set: the chart then shows plain bars with nothing to compare them to.
    let limit: Double?
    let length: Int
    let updatedText: String
    var reload: () -> Void
    @Environment(\.colorScheme) private var scheme

    private static let half = 0.35   // half the width of a day's bar, in days
    private static let connector = Color(white: 0.5)   // opaque, so overlapping segments don't show as dots
    private static let dash = StrokeStyle(lineWidth: 1.5, dash: [5, 4])

    private var today: Budget.Day? { days.last }
    private var total: Double { today?.after ?? 0 }
    private var over: Bool { limit.map { total > $0 } ?? false }
    private var dark: Bool { scheme == .dark }
    private var budgetColor: Color { Budget.color(ratio: 1).color(dark: dark) }

    private func tint(_ day: Budget.Day) -> Color {
        guard let ratio = day.ratio else { return Color.accentColor.opacity(day.day == today?.day ? 1 : 0.55) }
        return Budget.color(ratio: ratio).color(dark: dark, muted: day.day != today?.day)
    }

    /// Day numbers to label: the first, every fifth and the last, except those close enough to today to collide
    /// with today's longer label.
    private var labelledDays: [Double] {
        let now = today?.day ?? 1
        let regular = ([1] + Array(stride(from: 5, through: length, by: 5)) + [length]).filter { abs($0 - now) > 3 }
        return Set(regular + [now]).sorted().map { Double($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let today = today {
                chart(today)
                    .frame(minHeight: 280)
                HStack {
                    Text("This month so far").fontWeight(.semibold)
                    Spacer()
                    Text(totalText).fontWeight(.semibold)
                }
                Text(explanation)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline) {
                Text("Estimated from Claude Code logs on this Mac, as of \(updatedText).")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Spacer()
                Button("Reload", action: reload)
            }
        }
    }

    private var totalText: String {
        let spent = Format.dollars(total, centsBelow: Format.historyCents)
        guard let limit = limit else { return spent }
        return "\(spent) of \(Format.dollars(limit, centsBelow: Format.historyCents))"
    }

    private var explanation: String {
        if limit == nil {
            return "Each bar is a day's spend, stacked on the days before. Set a monthly budget in Settings to see how each day compares."
        }
        return "Each bar is a day's spend, stacked on the days before. Colors compare a day with its budget: "
            + "blue is far under, orange is exactly on budget and red is 16 times over or more. "
            + "A day's budget is what is left of the limit, shared over the days left."
    }

    private func chart(_ today: Budget.Day) -> some View {
        let top = limit.map { over ? total * 1.05 : $0 } ?? total * 1.1
        return Chart {
            dayBars(today: today)
            if let budget = today.budget {
                budgetBox(today, budget: budget)
                budgetTrack(today, budget: budget)
            }
        }
        // End padding leaves the last day's label room; without it a narrow window cuts it to "…".
        .chartXScale(domain: 0.5...(Double(length) + 0.5), range: .plotDimension(endPadding: 14))
        .chartYScale(domain: 0...max(top, 0.01))
        .chartXAxis {
            AxisMarks(values: labelledDays) { value in
                AxisTick()
                AxisValueLabel(anchor: .top, collisionResolution: .disabled) { Text("\(Int(value.as(Double.self) ?? 0))") }
            }
        }
        .chartYAxis {
            if over || limit == nil {
                AxisMarks(position: .trailing) { value in
                    AxisGridLine()
                    AxisValueLabel { dollarLabel(value.as(Double.self) ?? 0) }
                }
            } else {
                AxisMarks(position: .trailing, values: limit.map { [$0] } ?? []) { value in
                    AxisTick()
                    AxisValueLabel { dollarLabel(value.as(Double.self) ?? 0) }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                ZStack(alignment: .topLeading) {
                    if let budget = today.budget { budgetNote(today, budget: budget, proxy: proxy, geometry: geometry) }
                }
            }
        }
        .padding(.bottom, limit == nil ? 0 : 20)   // room for the budget note under the axis labels
    }

    private func dollarLabel(_ v: Double) -> some View {
        Text(Format.dollars(v, centsBelow: v.rounded() == v ? 0 : Format.historyCents))
    }

    /// "budget: $X" under today's day number. Centered on the day, except near either end of the month, where it
    /// would run off the chart and instead grows inward from its day.
    private func budgetNote(_ today: Budget.Day, budget: Double, proxy: ChartProxy, geometry: GeometryProxy) -> some View {
        let plot = geometry[proxy.plotAreaFrame]
        let x = plot.minX + (proxy.position(forX: Double(today.day)) ?? 0)
        let side: Alignment = today.day <= 3 ? .leading : (today.day >= length - 2 ? .trailing : .center)
        // A zero-width frame puts the text's start, middle or end exactly on the day, whatever its width.
        return Text("budget: \(Format.dollars(budget, centsBelow: Format.historyCents))")
            .foregroundColor(budgetColor)
            .fixedSize()
            .frame(width: 0, alignment: side)
            .offset(x: x, y: plot.maxY + 22)
    }

    private func xs(_ day: Int, _ offset: Double) -> PlottableValue<Double> { .value("Day", Double(day) + offset) }

    /// Each day's bar, and the flat line joining it to the next day. A day with no usage is just that line.
    @ChartContentBuilder
    private func dayBars(today: Budget.Day) -> some ChartContent {
        let half = Self.half
        ForEach(days) { d in
            RectangleMark(xStart: xs(d.day, -half), xEnd: xs(d.day, half),
                          yStart: .value("Before", d.before), yEnd: .value("After", d.after))
                .foregroundStyle(tint(d))
            if d.cost == 0 {
                RuleMark(xStart: xs(d.day, -half), xEnd: xs(d.day, half), y: .value("Total", d.after))
                    .foregroundStyle(Self.connector)
            }
            if d.day < today.day {
                RuleMark(xStart: xs(d.day, half), xEnd: xs(d.day + 1, -half), y: .value("Total", d.after))
                    .foregroundStyle(Self.connector)
            }
        }
    }

    /// Today's budget, outlined above the running total so far.
    @ChartContentBuilder
    private func budgetBox(_ today: Budget.Day, budget: Double) -> some ChartContent {
        let (x0, x1) = (Double(today.day) - Self.half, Double(today.day) + Self.half)
        let (y0, y1) = (today.before, today.before + budget)
        let corners = [(x0, y0), (x1, y0), (x1, y1), (x0, y1), (x0, y0)]
        ForEach(corners.indices, id: \.self) { i in
            LineMark(x: .value("Day", corners[i].0), y: .value("Total", corners[i].1), series: .value("Line", "budget"))
                .foregroundStyle(budgetColor)
        }
    }

    /// The path that spends exactly the budget every remaining day and ends at the limit.
    @ChartContentBuilder
    private func budgetTrack(_ today: Budget.Day, budget: Double) -> some ChartContent {
        if let limit = limit, !over, today.day < length {
            LineMark(x: xs(today.day, Self.half), y: .value("Total", today.before + budget), series: .value("Line", "track"))
                .foregroundStyle(budgetColor)
                .lineStyle(Self.dash)
            LineMark(x: xs(length, 0.5), y: .value("Total", limit), series: .value("Line", "track"))
                .foregroundStyle(budgetColor)
                .lineStyle(Self.dash)
        }
    }
}

final class HistoryWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let model: HistoryModel

    init(store: ConfigStore) {
        model = HistoryModel(store: store)
        super.init()
    }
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

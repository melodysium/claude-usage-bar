import Foundation

/// One bar / table row: spend for an hour, a day or a month.
struct HistoryPoint: Identifiable {
    let start: Date
    let cost: Double
    var id: Date { start }
}

enum HistoryRange: String, CaseIterable, Identifiable {
    case hourly = "Hourly", daily = "Daily", thisMonth = "This month", monthly = "Monthly"
    var id: String { rawValue }
}

/// Turns a scan summary into the points to show. Hours, days and months with no usage are included as $0,
/// so the chart's time axis has no gaps.
enum HistoryPoints {
    static let hourlyCount = 24
    static let dailyCount = 30
    static let monthlyMaxCount = 12

    static func points(_ range: HistoryRange, _ summary: UsageHistory, calendar: Calendar) -> [HistoryPoint] {
        switch range {
        case .hourly: return hourly(summary, now: summary.updated, calendar: calendar)
        case .daily: return daily(summary, now: summary.updated, calendar: calendar)
        case .thisMonth: return thisMonth(summary, now: summary.updated, calendar: calendar)
        case .monthly: return monthly(summary, now: summary.updated, calendar: calendar)
        }
    }

    /// The last 24 hours, ending with the current (partial) hour.
    static func hourly(_ summary: UsageHistory, now: Date, calendar: Calendar) -> [HistoryPoint] {
        let thisHour = calendar.dateInterval(of: .hour, for: now)!.start
        return (0..<hourlyCount).reversed().compactMap { back in
            calendar.date(byAdding: .hour, value: -back, to: thisHour)
        }.map { HistoryPoint(start: $0, cost: summary.hourly[$0] ?? 0) }
    }

    /// The last 30 days, ending with today.
    static func daily(_ summary: UsageHistory, now: Date, calendar: Calendar) -> [HistoryPoint] {
        let today = calendar.startOfDay(for: now)
        return (0..<dailyCount).reversed().compactMap { back in
            calendar.date(byAdding: .day, value: -back, to: today)
        }.map { HistoryPoint(start: $0, cost: summary.daily[$0] ?? 0) }
    }

    /// Each day of this month so far, ending with today.
    static func thisMonth(_ summary: UsageHistory, now: Date, calendar: Calendar) -> [HistoryPoint] {
        let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: now))!
        let today = calendar.component(.day, from: now)
        return (0..<today).compactMap { calendar.date(byAdding: .day, value: $0, to: monthStart) }
            .map { calendar.startOfDay(for: $0) }
            .map { HistoryPoint(start: $0, cost: summary.daily[$0] ?? 0) }
    }

    /// From the first month with usage (at most `monthlyMaxCount` months back) up to this month.
    static func monthly(_ summary: UsageHistory, now: Date, calendar: Calendar) -> [HistoryPoint] {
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

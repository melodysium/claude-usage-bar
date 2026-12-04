// Run with ./test.sh. Plain asserts, no XCTest needed.
import Foundation

var failures = 0
func check(_ condition: Bool, _ message: String) {
    if let path = ProcessInfo.processInfo.environment["CHECK_LOG"], let handle = FileHandle(forWritingAtPath: path) {
        handle.seekToEndOfFile(); handle.write(Data("\(message)\n".utf8)); try? handle.close()   // for Tests/check-floor.sh
    }
    if !condition { failures += 1; print("FAIL: \(message)") }
}
func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

// MARK: Pricing
check(Pricing.price(for: "claude-sonnet-5-5")?.input == 2, "exact id")
check(Pricing.price(for: "claude-haiku-4-5-20251001")?.input == 1, "date-suffixed id")
check(Pricing.price(for: "claude-opus-4-1-20250805")?.output == 75, "date-suffixed id with dashes in the base")
check(Pricing.price(for: "claude-opus-5-6") == nil, "an unknown newer model must stay unpriced, not match opus-5")
check(Pricing.price(for: "gpt-5") == nil, "foreign model")

// MARK: Scanner fixtures
let root = FileManager.default.temporaryDirectory.appendingPathComponent("cub-tests-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: root.appendingPathComponent("proj"), withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: root) }
let logFile = root.appendingPathComponent("proj/session.jsonl")

let stamp = ISO8601DateFormatter().string(from: Date())
func line(_ request: String, model: String = "claude-sonnet-5-5", output: Int, input: Int = 2, cacheRead: Int = 0,
          cache5m: Int = 0, cache1h: Int = 0, extra: String = "", at time: String? = nil) -> String {
    """
    {"type":"assistant","requestId":"\(request)","timestamp":"\(time ?? stamp)","message":{"model":"\(model)","usage":{"input_tokens":\(input),"output_tokens":\(output),"cache_read_input_tokens":\(cacheRead),"cache_creation_input_tokens":\(cache5m + cache1h),"cache_creation":{"ephemeral_5m_input_tokens":\(cache5m),"ephemeral_1h_input_tokens":\(cache1h)}\(extra)}}}
    """
}
func write(_ lines: [String], append: Bool = false) throws {
    let text = lines.joined(separator: "\n") + "\n"
    if append, let handle = try? FileHandle(forWritingTo: logFile) {
        handle.seekToEndOfFile(); handle.write(Data(text.utf8)); try handle.close()
    } else {
        try text.write(to: logFile, atomically: true, encoding: .utf8)
    }
}

// One request logged on three lines (streamed): only the final one (most output) may count.
try write([
    line("req_a", output: 20, cacheRead: 40959, cache5m: 4000),
    line("req_a", output: 20, cacheRead: 40959, cache5m: 4000),
    line("req_a", output: 306, cacheRead: 40959, cache5m: 4000),
    "not json at all",
    line("req_b", model: "claude-opus-9-9", output: 5),   // unpriced
    "{\"type\":\"assistant\",\"message\":{\"model\":\"<synthetic>\",\"usage\":{}}}",
])
let scanner = UsageScanner()
var s = scanner.summary(logsFolder: root)
let expectedA = (2.0 * 2 + 306 * 10 + 40959 * 0.1 + 4000 * 2 * 1.25) / 1e6
check(close(s.today, expectedA), "streamed lines counted once: got \(s.today), want \(expectedA)")
check(close(s.month, s.today), "today is part of the month")
check(s.unpricedMessages == 1, "unknown model flagged, synthetic ignored: \(s.unpricedMessages)")
check(s.logsFolderFound, "folder found")

// Appended lines are picked up (incremental read); a repeated request in another file isn't double counted.
try write([line("req_c", output: 1000, cache1h: 1000)], append: true)
try write([line("req_a", output: 306, cacheRead: 40959, cache5m: 4000)], append: false)   // overwrites: now a smaller file
let other = root.appendingPathComponent("proj/resumed.jsonl")
try (line("req_a", output: 306, cacheRead: 40959, cache5m: 4000) + "\n").write(to: other, atomically: true, encoding: .utf8)
s = scanner.summary(logsFolder: root)
check(close(s.today, expectedA), "same request in two files counted once, truncated file re-read: \(s.today)")
try FileManager.default.removeItem(at: other)

try write([line("req_c", output: 1000, cache1h: 1000)], append: true)
s = scanner.summary(logsFolder: root)
let expectedC = (2.0 * 2 + 1000 * 10 + 1000 * 2 * 2) / 1e6
check(close(s.today, expectedA + expectedC), "appended line + 1h cache write: got \(s.today), want \(expectedA + expectedC)")

// Modifiers: Haiku 5.5 long-prompt tier, fast mode, US-only inference.
try write([
    line("h_short", model: "claude-haiku-5-5", output: 1000, input: 1000),
    line("h_long", model: "claude-haiku-5-5", output: 1000, input: 200_000),
    line("fast", model: "claude-opus-5-5", output: 1000, extra: ",\"speed\":\"fast\""),
    line("us", model: "claude-sonnet-5-5", output: 1000, extra: ",\"inference_geo\":\"us\""),
])
s = scanner.summary(logsFolder: root)
let expected = (1000 * 0.1 + 1000 * 0.5) / 1e6
    + (200_000 * 0.5 + 1000 * 2.5) / 1e6
    + (2.0 * 4 + 1000 * 20) * 2 / 1e6
    + (2.0 * 2 + 1000 * 10) * 1.1 / 1e6
check(close(s.today, expected), "price modifiers: got \(s.today), want \(expected)")

// Edge cases in the chunked reader, in a fresh folder.
let root2 = FileManager.default.temporaryDirectory.appendingPathComponent("cub-tests2-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: root2, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: root2) }
let big = root2.appendingPathComponent("big.jsonl")
let chunk = UsageScanner.chunkSize
let target = line("straddle", output: 100)
// A filler line that ends 14 bytes before the 4 MiB chunk boundary, so the real line below straddles it.
let filler = String(repeating: "x", count: chunk - 15) + "\n"
try (filler + target + "\n").write(to: big, atomically: true, encoding: .utf8)
let scanner2 = UsageScanner()
var s2 = scanner2.summary(logsFolder: root2)
check(close(s2.today, (2.0 * 2 + 100 * 10) / 1e6), "line straddling the chunk boundary is parsed: \(s2.today)")

// A last line without its newline isn't counted until it's complete (it may still be mid-write).
let partial = root2.appendingPathComponent("partial.jsonl")
try (line("p1", output: 10) + "\n" + line("p2", output: 20)).write(to: partial, atomically: true, encoding: .utf8)
let before = scanner2.summary(logsFolder: root2).today
let handle = try FileHandle(forWritingTo: partial)
handle.seekToEndOfFile(); handle.write(Data("\n".utf8)); try handle.close()
s2 = scanner2.summary(logsFolder: root2)
check(close(s2.today - before, (2.0 * 2 + 20 * 10) / 1e6), "partial last line counted once it is complete: \(s2.today - before)")

// Cross-file: the larger-output copy sits in a later file and must win.
let early = root2.appendingPathComponent("a-early.jsonl"), late = root2.appendingPathComponent("z-late.jsonl")
try (line("dup", output: 10) + "\n").write(to: early, atomically: true, encoding: .utf8)
try (line("dup", output: 500) + "\n").write(to: late, atomically: true, encoding: .utf8)
let withDup = scanner2.summary(logsFolder: root2).today - s2.today
check(close(withDup, (2.0 * 2 + 500 * 10) / 1e6), "largest-output copy wins across files: \(withDup)")

// History: usage from earlier months lands in its own day and month, and stays out of today / this month.
let root3 = FileManager.default.temporaryDirectory.appendingPathComponent("cub-tests3-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: root3, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: root3) }
let jan15 = "2020-01-15T12:00:00Z", jan20 = "2020-01-20T12:00:00Z", feb3 = "2020-02-03T12:00:00Z"
try [line("j1", output: 100, at: jan15), line("j2", output: 200, at: jan15), line("j3", output: 300, at: jan20),
     line("f1", output: 400, at: feb3), line("now", output: 500)].joined(separator: "\n")
    .appending("\n").write(to: root3.appendingPathComponent("h.jsonl"), atomically: true, encoding: .utf8)
let history = UsageScanner().history(logsFolder: root3)
let nowSummary = UsageScanner().summary(logsFolder: root3)
func cost(_ output: Double) -> Double { (2.0 * 2 + output * 10) / 1e6 }
var cal = Calendar(identifier: .gregorian)
cal.timeZone = TimeZone.autoupdatingCurrent
let iso = ISO8601DateFormatter()
func day(_ stamp: String) -> Date { cal.startOfDay(for: iso.date(from: stamp)!) }
check(history.daily.count == 4, "four distinct days with usage: \(history.daily.count)")
check(close(history.daily[day(jan15)] ?? -1, cost(100) + cost(200)), "two messages on one day are summed")
check(close(history.daily[day(jan20)] ?? -1, cost(300)), "another day in the same month")
check(history.hourly.count == 4, "four distinct hours with usage: \(history.hourly.count)")
func hour(_ stamp: String) -> Date { cal.dateInterval(of: .hour, for: iso.date(from: stamp)!)!.start }
check(close(history.hourly[hour(jan15)] ?? -1, cost(100) + cost(200)), "two messages in one hour are summed")
check(close(history.hourly[hour(feb3)] ?? -1, cost(400)), "hour keys match Calendar's hour boundaries")
check(history.hourly.keys.allSatisfy { cal.component(.minute, from: $0) == 0 && cal.component(.second, from: $0) == 0 },
      "hour keys sit on the hour")
check(close(nowSummary.today, cost(500)) && close(nowSummary.month, cost(500)), "old usage stays out of today and this month")
let months = history.monthly(calendar: cal)
func monthStart(_ stamp: String) -> Date { cal.date(from: cal.dateComponents([.year, .month], from: iso.date(from: stamp)!))! }
check(months.count == 3, "three distinct months: \(months.count)")
check(close(months[monthStart(jan15)] ?? -1, cost(100) + cost(200) + cost(300)), "days roll up into their month")
check(close(months[monthStart(feb3)] ?? -1, cost(400)), "next month is separate")

// summary() reads only files touched this month; history() reads them all, deduplicating across files.
let root4 = FileManager.default.temporaryDirectory.appendingPathComponent("cub-tests4-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: root4, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: root4) }
let fresh = root4.appendingPathComponent("fresh.jsonl"), stale = root4.appendingPathComponent("stale.jsonl")
try (line("shared", output: 100) + "\n").write(to: fresh, atomically: true, encoding: .utf8)
try (line("shared", output: 900) + "\n" + line("only_old", output: 700) + "\n").write(to: stale, atomically: true, encoding: .utf8)
try FileManager.default.setAttributes([.modificationDate: iso.date(from: "2020-01-15T12:00:00Z")!], ofItemAtPath: stale.path)
let monthOnly = UsageScanner().summary(logsFolder: root4)
check(close(monthOnly.today, cost(100)), "summary skips files untouched this month: \(monthOnly.today)")
let everything = UsageScanner().history(logsFolder: root4)
let todayKey = cal.startOfDay(for: Date())
check(close(everything.daily[todayKey] ?? -1, cost(900) + cost(700)),
      "history reads old files and keeps the larger copy of a request seen in two files: \(everything.daily[todayKey] ?? -1)")
check(!UsageScanner().history(logsFolder: root4.appendingPathComponent("nope")).logsFolderFound, "history: missing folder reported")

// History points: zero-filled and in order.
let nowPoint = iso.date(from: "2020-02-03T12:30:00Z")!
var hist = UsageHistory()
hist.updated = nowPoint
hist.hourly[hour(feb3)] = 1.5
hist.daily[day(feb3)] = 2.5
hist.daily[day(jan15)] = 1
let hourlyPoints = HistoryPoints.points(.hourly, hist, calendar: cal)
check(hourlyPoints.count == 24 && hourlyPoints.last?.start == hour(feb3), "hourly: 24 hours ending with the current one")
check(close(hourlyPoints.last?.cost ?? -1, 1.5) && close(hourlyPoints.first?.cost ?? -1, 0), "hourly: gaps are $0")
let dailyPoints = HistoryPoints.points(.daily, hist, calendar: cal)
check(dailyPoints.count == 30 && dailyPoints.last?.start == day(feb3), "daily: 30 days ending today")
check(dailyPoints.first?.start == cal.date(byAdding: .day, value: -29, to: day(feb3)), "daily: starts 29 days before today")
check(close(dailyPoints.map(\.cost).reduce(0, +), 2.5 + 1), "daily: totals kept (jan 15 is within 30 days of feb 3)")
let monthlyPoints = HistoryPoints.points(.monthly, hist, calendar: cal)
check(monthlyPoints.map(\.start) == [monthStart(jan15), monthStart(feb3)], "monthly: from first month with usage to this month")

// Month to date: one point per day so far.
let thisMonthPoints = HistoryPoints.points(.thisMonth, hist, calendar: cal)
check(thisMonthPoints.count == 3 && thisMonthPoints.first?.start == cal.date(from: DateComponents(year: 2020, month: 2, day: 1)),
      "this month: day 1 through today (Feb 3)")
check(close(thisMonthPoints.map(\.cost).reduce(0, +), 2.5) && close(thisMonthPoints.last?.cost ?? -1, 2.5),
      "this month: only this month's days count")

// Budget colors: blue at 0, orange at the budget, red at 16x, and log-spaced in between.
func hue(_ ratio: Double) -> Double { Budget.color(ratio: ratio).hue }
check(hue(0) == 0.58 && hue(-5) == 0.58 && hue(.nan) == 0.58, "no spend (or nonsense) is blue")
check(close(hue(1), 0.08), "exactly the budget is orange")
check(close(hue(16), 0) && close(hue(1000), 0) && close(hue(.infinity), 0), "16x and beyond is red")
check(close(hue(1.0 / 3), 0.33) && close(hue(2.0 / 3), 0.15), "green and yellow sit a third of the way along")
let linearHues = stride(from: 0.0, through: 1.0, by: 0.05).map(hue)
check(zip(linearHues, linearHues.dropFirst()).allSatisfy { $0 > $1 }, "hue falls steadily up to the budget")
let logSteps = [1.0, 2, 4, 8, 16].map { Budget.position(ratio: $0) }
check(zip(logSteps, logSteps.dropFirst()).allSatisfy { close($1 - $0, 0.25) }, "1x, 2x, 4x, 8x, 16x are evenly spaced: \(logSteps)")
check(close(Budget.position(ratio: 0.5), 0.5), "linear below the budget")
check(Budget.color(ratio: 3).saturation == 1 && Budget.color(ratio: 3).brightness == 1, "curve colors are full strength")
check(Budget.ratio(spend: 3, budget: 2) == 1.5 && Budget.ratio(spend: 0, budget: 0) == 0
      && Budget.ratio(spend: 1, budget: 0) == .infinity, "ratio, including no budget left")

// Budgets: the unspent limit shared over the days left, or an even slice once over the limit.
check(close(Budget.daily(limit: 300, spentBefore: 0, monthTotal: 10, day: 1, daysInMonth: 30), 10), "day 1: limit / days")
check(close(Budget.daily(limit: 300, spentBefore: 100, monthTotal: 120, day: 11, daysInMonth: 30), 10),
      "$200 left over 20 days (day 11 to 30) is $10")
check(close(Budget.daily(limit: 300, spentBefore: 250, monthTotal: 260, day: 30, daysInMonth: 30), 50), "last day: all that's left")
check(close(Budget.daily(limit: 300, spentBefore: 290, monthTotal: 310, day: 20, daysInMonth: 30), 10),
      "over the limit: limit / days, however much was left")
check(close(Budget.daily(limit: 300, spentBefore: 300, monthTotal: 300, day: 20, daysInMonth: 30), 10),
      "nothing left to share falls back to the even slice")
let feb2020 = iso.date(from: "2020-02-15T12:00:00Z")!
check(Budget.daysInMonth(of: feb2020, calendar: cal) == 29, "leap February")
check(close(Budget.today(limit: 290, today: 5, month: 105, now: feb2020, calendar: cal), 190.0 / Double(29 - cal.component(.day, from: feb2020) + 1)),
      "today's budget leaves out today's own spend")

let days = Budget.monthDays(daily: [day(feb3): 30, day("2020-02-01T12:00:00Z"): 10], limit: 290, now: nowPoint, calendar: cal)
check(days.map(\.day) == [1, 2, 3], "month days run from 1 to today")
check(days.map(\.before) == [0, 10, 10] && days.map(\.after) == [10, 10, 40], "running totals; empty days are flat")
check(close(days[0].budget, 10) && close(days[1].budget, 280.0 / 28) && close(days[2].budget, 280.0 / 27),
      "each day's budget uses only what was spent before it: \(days.map(\.budget))")
let over = Budget.monthDays(daily: [day(feb3): 400], limit: 290, now: nowPoint, calendar: cal)
check(over.allSatisfy { close($0.budget, 10) }, "over the limit every day uses limit / days")

// Month pace: the month's spend against the limit spread evenly over the days so far (today counted whole).
check(close(Budget.monthToDateBudget(limit: 300, day: 15, daysInMonth: 30), 150), "halfway through: half the limit")
check(close(Budget.monthToDateBudget(limit: 290, day: 29, daysInMonth: 29), 290), "last day: the whole limit")
func paceRatio(_ month: Double, now: Date = feb2020) -> Double { Budget.monthRatio(limit: 290, month: month, now: now, calendar: cal) }
check(close(paceRatio(290.0 * 15 / 29), 1) && close(Budget.position(ratio: paceRatio(290.0 * 15 / 29)), 1), "exactly on pace is orange")
check(close(Budget.position(ratio: paceRatio(290.0 * 15 / 29 / 2)), 0.5), "half the pace is halfway along blue to orange")
check(close(Budget.position(ratio: paceRatio(290.0 * 15 / 29 * 2)), 1.25), "2x the pace is a quarter of the way to red")
check(close(Budget.position(ratio: paceRatio(290.0 * 15 / 29 * 4)), 1.5), "4x the pace is halfway to red")
check(paceRatio(0) == 0, "no spend is blue")
check(Budget.monthRatio(limit: 0, month: 1, now: feb2020, calendar: cal) == .infinity, "spend with no limit is off the scale")
check(close(Budget.monthRatio(limit: 290, month: 290, now: iso.date(from: "2020-02-29T12:00:00Z")!, calendar: cal), 1),
      "the whole limit spent by the end of the month is exactly on pace")
check(Budget.isTodayNotable(today: 10, month: 100) && !Budget.isTodayNotable(today: 9.9, month: 100),
      "today is notable from a tenth of the month's spend")
check(!Budget.isTodayNotable(today: 0, month: 0) && Budget.isTodayNotable(today: 5, month: 5), "no spend: not notable; all of it today: notable")

// Dollar formatting: "show cents below".
check(Format.dollars(12.34, centsBelow: 100) == "$12.34", "under the cutoff shows cents")
check(Format.dollars(123.45, centsBelow: 100) == "$123", "over the cutoff rounds to dollars")
check(Format.dollars(100, centsBelow: 100) == "$100", "the cutoff itself is whole dollars (the old behavior)")
check(Format.dollars(99.996, centsBelow: 100) == "$100", "rounds up across the cutoff instead of showing $100.00")
check(Format.dollars(0.4, centsBelow: 0) == "$0" && Format.dollars(12.34, centsBelow: 0) == "$12", "0 never shows cents")
check(Format.dollars(123456.78, centsBelow: .infinity) == "$123456.78", "infinity always shows cents")
check(Format.dollars(999.99, centsBelow: 1000) == "$999.99" && Format.dollars(1000, centsBelow: 1000) == "$1000", "1000 cutoff")
check(Settings.centsBelowChoices == [0, 1, 10, 100, 1000, .infinity], "choices: 0, powers of ten to 1000, infinity")
check(Settings.centsBelowChoices[Settings.defaultCentsBelowIndex] == 100, "default is the original $100 behavior")
check(Format.centsThreshold(0) == "$0 (never)" && Format.centsThreshold(.infinity) == "∞ (always)"
      && Format.centsThreshold(100) == "$100", "slider labels")

// Easter egg phrases stay on one line, are distinct, and don't repeat back to back.
check(EasterEgg.phrases.allSatisfy { !$0.isEmpty && $0.count <= EasterEgg.maxLength && !$0.contains("\n") },
      "phrases fit on one line: \(EasterEgg.phrases.filter { $0.count > EasterEgg.maxLength })")
check(Set(EasterEgg.phrases).count == EasterEgg.phrases.count, "phrases are unique")
check(EasterEgg.phrases[0] == "why are you like this?", "the original line is first")
check((0..<200).allSatisfy { _ in EasterEgg.next(after: EasterEgg.phrases[0]) != EasterEgg.phrases[0] }, "never repeats the current phrase")

// Missing folder.
check(!scanner.summary(logsFolder: root.appendingPathComponent("nope")).logsFolderFound, "missing folder reported")

print(failures == 0 ? "All checks passed." : "\(failures) check(s) failed.")
exit(failures == 0 ? 0 : 1)

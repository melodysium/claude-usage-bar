// Shared by the check files. Plain asserts, no XCTest needed.
import Foundation

var failures = 0
func check(_ condition: Bool, _ message: String) {
    if let path = ProcessInfo.processInfo.environment["CHECK_LOG"], let handle = FileHandle(forWritingAtPath: path) {
        // Computed decimals in a message differ in their last digits between runs (the order sums are added in changes),
        // so the log, which Tests/check-floor.sh compares by text, has them replaced.
        let stable = message.replacingOccurrences(of: "-?[0-9]+\\.[0-9]+(e-?[0-9]+)?", with: "#", options: .regularExpression)
        handle.seekToEndOfFile(); handle.write(Data("\(stable)\n".utf8)); try? handle.close()   // for Tests/check-floor.sh
    }
    if !condition { failures += 1; print("FAIL: \(message)") }
}
func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

// MARK: Fixtures and helpers shared across areas
let stamp = ISO8601DateFormatter().string(from: Date())
func line(_ request: String, model: String = "claude-sonnet-5-5", output: Int, input: Int = 2, cacheRead: Int = 0,
          cache5m: Int = 0, cache1h: Int = 0, extra: String = "", at time: String? = nil) -> String {
    """
    {"type":"assistant","requestId":"\(request)","timestamp":"\(time ?? stamp)","message":{"model":"\(model)","usage":{"input_tokens":\(input),"output_tokens":\(output),"cache_read_input_tokens":\(cacheRead),"cache_creation_input_tokens":\(cache5m + cache1h),"cache_creation":{"ephemeral_5m_input_tokens":\(cache5m),"ephemeral_1h_input_tokens":\(cache1h)}\(extra)}}}
    """
}
func cost(_ output: Double) -> Double { (2.0 * 2 + output * 10) / 1e6 }
let cal = Periods.calendar(timeZone: .autoupdatingCurrent)
let iso = ISO8601DateFormatter()
func day(_ stamp: String) -> Date { cal.startOfDay(for: iso.date(from: stamp)!) }
func hour(_ stamp: String) -> Date { cal.dateInterval(of: .hour, for: iso.date(from: stamp)!)!.start }
func monthStart(_ stamp: String) -> Date { cal.date(from: cal.dateComponents([.year, .month], from: iso.date(from: stamp)!))! }
/// An ISO timestamp for a wall-clock time in the machine's time zone, so a fixture lands on the same local day
/// wherever the checks run (test.sh runs them in more than one zone).
func localStamp(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12, minute: Int = 0) -> String {
    iso.string(from: cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!)
}
let jan15 = localStamp(2020, 1, 15), jan20 = localStamp(2020, 1, 20), feb3 = localStamp(2020, 2, 3)
let nowPoint = iso.date(from: localStamp(2020, 2, 3, minute: 30))!
let feb2020 = iso.date(from: localStamp(2020, 2, 15))!

/// Scan inputs for a folder, in the machine's time zone, for tests that do not care which weekday weeks start on.
func inputs(_ folder: URL, firstWeekday: Int = 1) -> ScanInputs {
    ScanInputs(logsFolder: folder, timeZone: .current, firstWeekday: firstWeekday, refreshSeconds: 60)
}

/// A summary with the given spend per day (stamps from `localStamp`), as if scanned at `now` with weeks starting on `firstWeekday`.
func makeSummary(_ spends: [(String, Double)], now: String, firstWeekday: Int = 1) -> UsageSummary {
    var summary = UsageSummary(inputs: inputs(URL(fileURLWithPath: "/nonexistent"), firstWeekday: firstWeekday), now: iso.date(from: now)!)
    for (stamp, amount) in spends { summary.days[day(stamp)] = amount }
    return summary
}

/// Readings for a summary, read in the machine's zone with the weekday it was scanned with unless told otherwise.
func makeReadings(_ summary: UsageSummary, _ budgets: Budgets, firstWeekday: Int? = nil, timeZone: TimeZone = .current) -> Readings {
    Readings.make(summary: summary, budgets: budgets, timeZone: timeZone, firstWeekday: firstWeekday ?? summary.inputs.firstWeekday)
}

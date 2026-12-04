import Foundation

func testScanner() throws {
    // MARK: Scanner fixtures
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("cub-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root.appendingPathComponent("proj"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let logFile = root.appendingPathComponent("proj/session.jsonl")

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
    try [line("j1", output: 100, at: jan15), line("j2", output: 200, at: jan15), line("j3", output: 300, at: jan20),
         line("f1", output: 400, at: feb3), line("now", output: 500)].joined(separator: "\n")
        .appending("\n").write(to: root3.appendingPathComponent("h.jsonl"), atomically: true, encoding: .utf8)
    let history = UsageScanner().history(logsFolder: root3)
    let nowSummary = UsageScanner().summary(logsFolder: root3)
    check(history.daily.count == 4, "four distinct days with usage: \(history.daily.count)")
    check(close(history.daily[day(jan15)] ?? -1, cost(100) + cost(200)), "two messages on one day are summed")
    check(close(history.daily[day(jan20)] ?? -1, cost(300)), "another day in the same month")
    check(history.hourly.count == 4, "four distinct hours with usage: \(history.hourly.count)")
    check(close(history.hourly[hour(jan15)] ?? -1, cost(100) + cost(200)), "two messages in one hour are summed")
    check(close(history.hourly[hour(feb3)] ?? -1, cost(400)), "hour keys match Calendar's hour boundaries")
    check(history.hourly.keys.allSatisfy { cal.component(.minute, from: $0) == 0 && cal.component(.second, from: $0) == 0 },
          "hour keys sit on the hour")
    check(close(nowSummary.today, cost(500)) && close(nowSummary.month, cost(500)), "old usage stays out of today and this month")
    let months = history.monthly(calendar: cal)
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
    // Missing folder.
    check(!scanner.summary(logsFolder: root.appendingPathComponent("nope")).logsFolderFound, "missing folder reported")
}

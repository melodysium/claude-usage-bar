import Foundation

/// The scanner reports spend per day from the start of this week or month, whichever is earlier, and nothing before.
func testScanWindow() throws {
    func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cub-window-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    func put(_ lines: [String], in dir: URL, as name: String, modified: Date? = nil) throws {
        let url = dir.appendingPathComponent(name)
        try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
        if let modified = modified { try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path) }
    }
    func date(_ stamp: String) -> Date { iso.date(from: stamp)! }

    // A Wednesday that is the first of April: a Sunday-start week began on March 29, in the previous month.
    let apr1 = localStamp(2020, 4, 1), mar31 = localStamp(2020, 3, 31), mar30 = localStamp(2020, 3, 30)
    let mar29 = localStamp(2020, 3, 29), mar28 = localStamp(2020, 3, 28)
    let now = date(apr1)

    let dir = try folder()
    defer { try? FileManager.default.removeItem(at: dir) }
    try put([line("old", output: 100, at: mar28), line("s1", output: 200, at: mar29), line("s2", output: 300, at: mar31),
             line("u1", model: "claude-opus-9-9", output: 5, at: mar30), line("t1", output: 400, at: apr1),
             line("u2", model: "claude-opus-9-9", output: 5, at: apr1)], in: dir, as: "a.jsonl")
    let scanner = UsageScanner()
    let sunday = inputs(dir, firstWeekday: 1)
    let s = scanner.summary(sunday, now: now)

    check(s.coversFrom == day(mar29), "coverage starts at the week start when that is before the month start")
    check(s.days.keys.sorted() == [day(mar29), day(mar31), day(apr1)].sorted(),
          "days holds only days from coversFrom on, even though the file also has March 28: \(s.days.count)")
    check(close(s.today, cost(400)) && close(s.month, cost(400)), "today and month are derived from days: April 1 only")
    check(close(s.days[day(mar29)] ?? -1, cost(200)) && close(s.days[day(mar31)] ?? -1, cost(300)), "last month's days in the week keep their own totals")
    check(s.unpricedMessages == 1, "unpriced messages count this month only: \(s.unpricedMessages)")
    check(s.inputs == sunday && s.updated == now, "the summary carries the inputs and the time it was made for")
    check(s.logsFolderFound, "window scan: folder found")

    // The same scanner, now with weeks starting on Monday: its cache still holds March 28 and 29, which must not leak.
    let monday = inputs(dir, firstWeekday: 2)
    let m = scanner.summary(monday, now: now)
    check(m.coversFrom == day(mar30), "a Monday week starts on March 30")
    check(m.days.keys.sorted() == [day(mar31), day(apr1)].sorted(), "cached older days do not leak past the new coverage: \(m.days.count)")
    check(m.inputs == monday && m.inputs != sunday, "changing the week start changes the inputs")

    // A file counts if it was touched since coverage began, even though it was not touched this month.
    let dir2 = try folder()
    defer { try? FileManager.default.removeItem(at: dir2) }
    try put([line("w1", output: 700, at: mar30)], in: dir2, as: "in-window.jsonl", modified: date(mar30))
    try put([line("w2", output: 900, at: localStamp(2020, 3, 15))], in: dir2, as: "before-window.jsonl", modified: date(localStamp(2020, 3, 15)))
    let w = UsageScanner().summary(inputs(dir2, firstWeekday: 1), now: now)
    check(close(w.days[day(mar30)] ?? -1, cost(700)), "a file last touched in the week but before this month is read")
    check(w.days.count == 1, "a file untouched since before the window is not read: \(w.days.count)")

    // A request seen in two files counts once, with the larger copy, also for days before this month.
    let dir3 = try folder()
    defer { try? FileManager.default.removeItem(at: dir3) }
    try put([line("dup", output: 10, at: mar30), line("other", output: 20, at: mar30)], in: dir3, as: "a.jsonl")
    try put([line("dup", output: 500, at: mar30)], in: dir3, as: "b.jsonl")
    let d = UsageScanner().summary(inputs(dir3, firstWeekday: 1), now: now)
    check(close(d.days[day(mar30)] ?? -1, cost(500) + cost(20)), "a duplicate across files counts once in the window: \(d.days[day(mar30)] ?? -1)")

    // Month start inside the week, and the month before the week: coverage is the earlier of the two.
    let feb20 = date(localStamp(2020, 2, 20))   // a Thursday; the Monday week began on the 17th, the month on the 1st
    check(inputs(dir, firstWeekday: 2).coversFrom(now: feb20) == day(localStamp(2020, 2, 1)), "coverage starts at the month start when that is earlier")

    // No folder: still a summary for these inputs, with nothing in it.
    let none = scanner.summary(inputs(dir.appendingPathComponent("nope")), now: now)
    check(!none.logsFolderFound && none.days.isEmpty && none.coversFrom == day(mar29), "a missing folder gives an empty summary that still says what it covers")

    // A file whose last touch is before the window cannot hold lines from inside it (a log line is never newer than its
    // file), so it is skipped without being read. Restored or copied logs that keep an old mtime would be missed.
    let dir4 = try folder()
    defer { try? FileManager.default.removeItem(at: dir4) }
    try put([line("late", output: 800, at: mar30)], in: dir4, as: "old-mtime.jsonl", modified: date(localStamp(2020, 3, 15)))
    let skipped = UsageScanner().summary(inputs(dir4, firstWeekday: 1), now: now)
    check(skipped.days.isEmpty, "a file last touched before the window is skipped even if a line claims a later time")

    // Day keys follow the scan's own time zone, not the machine's, also across a daylight saving change.
    let newYork = TimeZone(identifier: "America/New_York")!
    let ny = Periods.calendar(timeZone: newYork)
    func nyStamp(_ day: Int, _ hour: Int, _ minute: Int = 0) -> String {
        iso.string(from: DateComponents(calendar: ny, timeZone: newYork, year: 2020, month: 3, day: day, hour: hour, minute: minute).date!)
    }
    let dir5 = try folder()
    defer { try? FileManager.default.removeItem(at: dir5) }
    try put([line("n7", output: 100, at: nyStamp(7, 12)), line("n8a", output: 200, at: nyStamp(8, 12)), line("n8b", output: 300, at: nyStamp(8, 23, 30)),
             line("n9a", output: 400, at: nyStamp(9, 0, 30)), line("n9b", output: 500, at: nyStamp(9, 12))], in: dir5, as: "ny.jsonl")
    let nyInputs = ScanInputs(logsFolder: dir5, timeZone: newYork, firstWeekday: 1, refreshSeconds: 60)
    let nyNow = DateComponents(calendar: ny, timeZone: newYork, year: 2020, month: 3, day: 10, hour: 12).date!
    let n = UsageScanner().summary(nyInputs, now: nyNow)
    func nyDay(_ d: Int) -> Date { ny.startOfDay(for: DateComponents(calendar: ny, timeZone: newYork, year: 2020, month: 3, day: d, hour: 12).date!) }
    check(n.days.keys.sorted() == [nyDay(7), nyDay(8), nyDay(9)],
          "lines around New York midnight, across the spring-forward day, land on three New York days: \(n.days.count)")
    check(close(n.days[nyDay(8)] ?? -1, cost(200) + cost(300)) && close(n.days[nyDay(9)] ?? -1, cost(400) + cost(500)),
          "the 23-hour day keeps both of its lines and the next day starts at New York midnight")
    check(n.coversFrom == nyDay(1), "coverage in New York starts at the month start")
}

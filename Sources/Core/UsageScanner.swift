import Foundation

/// What the menu bar needs: spend per day from the start of this week or month (whichever is earlier) up to now.
/// Today, this week and this month are all derived from `days`, so they cannot disagree with each other.
struct UsageSummary {
    /// Estimated spend per calendar day, keyed by the start of that day in `inputs`' time zone. Holds only days at or
    /// after `coversFrom`, because older days would be incomplete (files untouched since then are not read). Days with
    /// no usage are absent.
    var days: [Date: Double] = [:]
    /// The first day `days` covers. A period that starts before it cannot be totalled from this summary.
    var coversFrom: Date
    /// What this summary was made for. Periods are cut with the same time zone and weekday it was keyed with.
    var inputs: ScanInputs
    /// Messages this month from models missing in `Pricing.table` (counted as $0).
    var unpricedMessages = 0
    var logsFolderFound = true
    var updated = Date()

    init(inputs: ScanInputs, now: Date) {
        self.inputs = inputs
        self.updated = now
        self.coversFrom = inputs.coversFrom(now: now)
    }

    private var calendar: Calendar { inputs.calendar }

    var today: Double { days[calendar.startOfDay(for: updated)] ?? 0 }

    var month: Double {
        let start = Periods.startOfMonth(containing: updated, calendar: calendar)
        return days.reduce(0) { $1.key >= start ? $0 + $1.value : $0 }
    }
}

/// Estimated spend over time, for the history window. Computed on demand and not kept after the window closes.
struct UsageHistory {
    var logsFolderFound = true
    var updated = Date()
    /// Estimated spend per calendar day, keyed by the start of that day. Days with no usage are absent.
    var daily: [Date: Double] = [:]
    /// Estimated spend per clock hour, keyed by the start of that hour. Hours with no usage are absent.
    var hourly: [Date: Double] = [:]

    /// Spend per calendar month (keyed by the start of the month), summed from `daily`.
    func monthly(calendar: Calendar) -> [Date: Double] {
        var totals: [Date: Double] = [:]
        for (day, cost) in daily {
            totals[calendar.date(from: calendar.dateComponents([.year, .month], from: day))!, default: 0] += cost
        }
        return totals
    }
}

/// Reads Claude Code's JSONL transcripts and estimates cost from token counts.
/// Not thread-safe: use one instance per serial queue.
final class UsageScanner {
    private struct Entry {
        let date: Date
        let output: Double
        let cost: Double?   // nil = model has no known price
    }

    private struct CachedFile {
        var identity: NSObjectProtocol?   // changes if the file is replaced rather than appended to
        var modified = Date.distantPast
        var size = -1
        /// Bytes already parsed: only complete lines, so appends are picked up without re-reading.
        var offset: UInt64 = 0
        var entries: [String: Entry] = [:]
    }

    /// Bytes read from a log file at a time.
    static let chunkSize = 256 * 1024

    private var cache: [String: CachedFile] = [:]
    private let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let isoPlain = ISO8601DateFormatter()

    private func logFiles(in folder: URL, keys: [URLResourceKey]) -> FileManager.DirectoryEnumerator? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue
        else { return nil }
        return FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys)
    }

    private func gregorianCalendar() -> Calendar {
        Periods.calendar(timeZone: .autoupdatingCurrent)
    }

    // MARK: Summary (every refresh)

    /// Spend per day since the start of this week or month, whichever is earlier. Only files touched since then are
    /// read, and parsed lines are kept so a later scan reads just what was appended.
    func summary(_ inputs: ScanInputs, now: Date = Date()) -> UsageSummary {
        var result = UsageSummary(inputs: inputs, now: now)
        let logsFolder = inputs.logsFolder

        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .fileResourceIdentifierKey]
        guard let files = logFiles(in: logsFolder, keys: keys) else {
            result.logsFolderFound = false
            return result
        }

        let calendar = inputs.calendar
        let monthStart = Periods.startOfMonth(containing: now, calendar: calendar)
        let coversFrom = result.coversFrom

        var merged: [String: Entry] = [:]
        var seenPaths = Set<String>()
        for case let url as URL in files where url.pathExtension == "jsonl" {
            let values = try? url.resourceValues(forKeys: Set(keys))
            // A file untouched since before the window starts can't hold messages from it.
            guard let modified = values?.contentModificationDate, modified >= coversFrom else { continue }
            let size = values?.fileSize ?? 0
            seenPaths.insert(url.path)

            var file = cache[url.path] ?? CachedFile()
            let identity = values?.fileResourceIdentifier
            let replaced = file.identity.map { !$0.isEqual(identity) } ?? false
            if replaced || size < Int(file.offset) { file = CachedFile() }   // replaced or truncated: start over
            file.identity = identity
            if file.modified != modified || file.size != size {
                // Only stamp the file as up to date if the read worked, so a failed read is retried next scan.
                if read(url, into: &file) {
                    file.modified = modified
                    file.size = size
                }
            }
            cache[url.path] = file

            // A request is logged on several lines (one per content block) and resumed sessions can
            // repeat it in other files. Keep the version with the most output tokens: the final one.
            for (key, entry) in file.entries {
                if let existing = merged[key], existing.output >= entry.output { continue }
                merged[key] = entry
            }
        }
        cache = cache.filter { seenPaths.contains($0.key) }

        for entry in merged.values where entry.date >= coversFrom {
            guard let cost = entry.cost else {
                if entry.date >= monthStart { result.unpricedMessages += 1 }
                continue
            }
            result.days[calendar.startOfDay(for: entry.date), default: 0] += cost
        }
        return result
    }

    // MARK: History (on demand)

    /// Hourly and daily spend across every log file. Nothing is cached: entries are folded into totals and dropped,
    /// so memory returns to normal afterwards. Call it on a background queue, on an instance of its own.
    func history(logsFolder: URL, now: Date = Date()) -> UsageHistory {
        var result = UsageHistory()
        result.updated = now
        guard let files = logFiles(in: logsFolder, keys: []) else {
            result.logsFolderFound = false
            return result
        }

        // One copy of each request across all files (the one with the most output tokens), as in `summary`.
        // Keyed by hash rather than by the request id string, to keep this small.
        var merged: [Int: Entry] = [:]
        for case let url as URL in files where url.pathExtension == "jsonl" {
            _ = readLines(url, from: 0) { line in
                guard let (key, entry) = parse(line: line), entry.cost != nil else { return }
                let id = key.hashValue
                if let existing = merged[id], existing.output >= entry.output { return }
                merged[id] = entry
            }
        }

        let calendar = gregorianCalendar()
        for entry in merged.values {
            guard let cost = entry.cost else { continue }
            let dayStart = calendar.startOfDay(for: entry.date)
            let hourStart = dayStart.addingTimeInterval((entry.date.timeIntervalSince(dayStart) / 3600).rounded(.down) * 3600)
            result.daily[dayStart, default: 0] += cost
            result.hourly[hourStart, default: 0] += cost
        }
        return result
    }

    // MARK: Parsing

    /// Parses complete lines from `file.offset` to the end of the file.
    @discardableResult
    private func read(_ url: URL, into file: inout CachedFile) -> Bool {
        guard let end = readLines(url, from: file.offset, { line in
            if let (key, entry) = parse(line: line) {
                if let existing = file.entries[key], existing.output >= entry.output { return }
                file.entries[key] = entry
            }
        }) else { return false }
        file.offset = end
        return true
    }

    /// Calls `body` with each complete line (no newline) from `offset` on, reading in chunks. Lines are passed as
    /// views into the read buffer, so lines nobody needs (most of a transcript) are never copied.
    /// Returns the offset just past the last complete line, or nil if the file couldn't be opened.
    private func readLines(_ url: URL, from offset: UInt64, _ body: (UnsafeRawBufferPointer) -> Void) -> UInt64? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: offset)) != nil else { return nil }

        var consumed = offset
        var pending = Data()
        var finished = false
        while !finished {
            autoreleasepool {
                guard let chunk = try? handle.read(upToCount: Self.chunkSize), !chunk.isEmpty else {
                    finished = true
                    return
                }
                pending.append(chunk)
                var start = 0
                pending.withUnsafeBytes { buffer in
                    guard let base = buffer.baseAddress else { return }
                    while start < buffer.count,
                          let found = memchr(base + start, Int32(UInt8(ascii: "\n")), buffer.count - start) {
                        let end = base.distance(to: UnsafeRawPointer(found))
                        body(UnsafeRawBufferPointer(start: base + start, count: end - start))
                        start = end + 1
                    }
                }
                consumed += UInt64(start)
                pending.removeSubrange(0..<start)   // keep only a partial last line
            }
        }
        return consumed
    }

    private static let usageNeedle = Array("\"usage\"".utf8)

    private func parse(line: UnsafeRawBufferPointer) -> (String, Entry)? {
        // Cheap byte search first: most lines (user messages, tool output) have no usage block.
        guard let base = line.baseAddress,
              Self.usageNeedle.withUnsafeBufferPointer({ memmem(base, line.count, $0.baseAddress!, $0.count) }) != nil,
              let obj = try? JSONSerialization.jsonObject(with: Data(bytes: base, count: line.count)) as? [String: Any],
              obj["type"] as? String == "assistant",
              let message = obj["message"] as? [String: Any],
              let model = message["model"] as? String, model != "<synthetic>",
              let usage = message["usage"] as? [String: Any],
              let stamp = obj["timestamp"] as? String,
              let date = isoFractional.date(from: stamp) ?? isoPlain.date(from: stamp)
        else { return nil }

        func tokens(_ dict: [String: Any], _ key: String) -> Double {
            (dict[key] as? NSNumber)?.doubleValue ?? 0
        }
        let key = (obj["requestId"] as? String) ?? (message["id"] as? String) ?? UUID().uuidString
        let output = tokens(usage, "output_tokens")

        guard let price = Pricing.price(for: model) else {
            return (key, Entry(date: date, output: output, cost: nil))
        }

        let input = tokens(usage, "input_tokens")
        let cacheRead = tokens(usage, "cache_read_input_tokens")
        var write5m = 0.0, write1h = 0.0
        let writeTotal = tokens(usage, "cache_creation_input_tokens")
        if let created = usage["cache_creation"] as? [String: Any] {
            write5m = tokens(created, "ephemeral_5m_input_tokens")
            write1h = tokens(created, "ephemeral_1h_input_tokens")
        }
        write5m += max(0, writeTotal - write5m - write1h)   // anything the breakdown doesn't account for

        var rates = (input: price.input, output: price.output, cacheRead: price.cacheRead)
        if let tier = price.longPrompt, input + cacheRead + write5m + write1h > tier.threshold {
            rates = (tier.input, tier.output, tier.cacheRead)
        }
        var cost = (input * rates.input
                    + output * rates.output
                    + cacheRead * rates.cacheRead
                    + write5m * rates.input * Pricing.cacheWrite5mMultiplier
                    + write1h * rates.input * Pricing.cacheWrite1hMultiplier) / 1_000_000
        if let fast = price.fastMultiplier, usage["speed"] as? String == "fast" { cost *= fast }
        if usage["inference_geo"] as? String == "us" { cost *= Pricing.usOnlyInferenceMultiplier }
        return (key, Entry(date: date, output: output, cost: cost))
    }
}

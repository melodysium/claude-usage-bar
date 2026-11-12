import Foundation

struct UsageSummary {
    var today = 0.0
    var month = 0.0
    /// Messages this month from models missing in `Pricing.table` (counted as $0).
    var unpricedMessages = 0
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
/// Not thread-safe: call from one serial queue.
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

    private var cache: [String: CachedFile] = [:]
    private let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let isoPlain = ISO8601DateFormatter()

    func summary(logsFolder: URL, now: Date = Date()) -> UsageSummary {
        var result = UsageSummary()
        result.updated = now

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: logsFolder.path, isDirectory: &isDirectory), isDirectory.boolValue,
              let files = FileManager.default.enumerator(
                at: logsFolder, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey, .fileResourceIdentifierKey])
        else {
            result.logsFolderFound = false
            return result
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.autoupdatingCurrent
        let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: now))!
        let todayStart = calendar.startOfDay(for: now)

        var merged: [String: Entry] = [:]
        var seenPaths = Set<String>()
        for case let url as URL in files where url.pathExtension == "jsonl" {
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .fileResourceIdentifierKey])
            guard let modified = values?.contentModificationDate else { continue }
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

        for entry in merged.values {
            guard let cost = entry.cost else {
                if entry.date >= monthStart { result.unpricedMessages += 1 }
                continue
            }
            let dayStart = calendar.startOfDay(for: entry.date)
            let hourStart = dayStart.addingTimeInterval((entry.date.timeIntervalSince(dayStart) / 3600).rounded(.down) * 3600)
            result.daily[dayStart, default: 0] += cost
            result.hourly[hourStart, default: 0] += cost
            if entry.date >= monthStart { result.month += cost }
            if entry.date >= todayStart { result.today += cost }
        }
        return result
    }

    // MARK: Parsing

    /// Parses complete lines from `file.offset` to the end of the file, in bounded chunks.
    @discardableResult
    private func read(_ url: URL, into file: inout CachedFile) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: file.offset)) != nil else { return false }

        let newline = UInt8(ascii: "\n")
        var pending = Data()
        var finished = false
        while !finished {
            autoreleasepool {
                guard let chunk = try? handle.read(upToCount: 4 * 1024 * 1024), !chunk.isEmpty else {
                    finished = true
                    return
                }
                pending.append(chunk)
                guard let lastNewline = pending.lastIndex(of: newline) else { return }
                let complete = pending[pending.startIndex...lastNewline]
                for line in complete.split(separator: newline) {
                    if let (key, entry) = parse(line: Data(line)) {
                        if let existing = file.entries[key], existing.output >= entry.output { continue }
                        file.entries[key] = entry
                    }
                }
                file.offset += UInt64(complete.count)
                pending = Data(pending[(lastNewline + 1)...])
            }
        }
        return true
    }

    private func parse(line: Data) -> (String, Entry)? {
        guard line.range(of: Data("\"usage\"".utf8)) != nil,   // cheap filter before JSON parsing
              let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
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

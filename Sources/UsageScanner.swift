import Foundation

struct UsageSummary {
    var today = 0.0
    var month = 0.0
    /// Messages this month from models missing in `Pricing.table` (counted as $0).
    var unpricedMessages = 0
    var logsFolderFound = true
    var updated = Date()
}

/// Reads Claude Code's JSONL transcripts and estimates cost from token counts.
/// Not thread-safe: call from one serial queue.
final class UsageScanner {
    private struct Entry {
        let key: String
        let day: String
        let cost: Double?   // nil = model has no known price
    }

    private struct CachedFile {
        let modified: Date
        let size: Int
        let entries: [Entry]
    }

    private var cache: [String: CachedFile] = [:]

    private let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    private let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let isoPlain = ISO8601DateFormatter()

    func summary(logsFolder: URL) -> UsageSummary {
        var result = UsageSummary()
        let calendar = Calendar.current
        let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: Date()))!
        let today = dayFormatter.string(from: Date())
        let monthPrefix = String(today.prefix(7))

        guard let files = FileManager.default.enumerator(
            at: logsFolder, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]
        ) else {
            result.logsFolderFound = false
            return result
        }

        var unique: [String: Entry] = [:]   // resumed sessions can repeat a message across files
        var seenPaths = Set<String>()
        for case let url as URL in files where url.pathExtension == "jsonl" {
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            guard let modified = values?.contentModificationDate, modified >= monthStart else { continue }
            let size = values?.fileSize ?? 0
            seenPaths.insert(url.path)
            if let hit = cache[url.path], hit.modified == modified, hit.size == size {
                for e in hit.entries { unique[e.key] = e }
            } else {
                let entries = autoreleasepool { parse(url) }
                cache[url.path] = CachedFile(modified: modified, size: size, entries: entries)
                for e in entries { unique[e.key] = e }
            }
        }
        cache = cache.filter { seenPaths.contains($0.key) }

        for e in unique.values where e.day.hasPrefix(monthPrefix) {
            guard let cost = e.cost else { result.unpricedMessages += 1; continue }
            result.month += cost
            if e.day == today { result.today += cost }
        }
        return result
    }

    private func parse(_ file: URL) -> [Entry] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        let marker = Data("\"usage\"".utf8)
        var entries: [Entry] = []
        for line in data.split(separator: UInt8(ascii: "\n")) {
            guard line.range(of: marker) != nil,   // cheap filter before JSON parsing
                  let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  obj["type"] as? String == "assistant",
                  let message = obj["message"] as? [String: Any],
                  let model = message["model"] as? String, model != "<synthetic>",
                  let usage = message["usage"] as? [String: Any],
                  let stamp = obj["timestamp"] as? String,
                  let date = isoFractional.date(from: stamp) ?? isoPlain.date(from: stamp)
            else { continue }

            func tokens(_ dict: [String: Any], _ key: String) -> Double {
                (dict[key] as? NSNumber)?.doubleValue ?? 0
            }
            let output = tokens(usage, "output_tokens")
            var write5m = 0.0, write1h = 0.0
            if let created = usage["cache_creation"] as? [String: Any] {
                write5m = tokens(created, "ephemeral_5m_input_tokens")
                write1h = tokens(created, "ephemeral_1h_input_tokens")
            } else {
                write5m = tokens(usage, "cache_creation_input_tokens")
            }

            var cost: Double?
            if let p = Pricing.price(for: model) {
                cost = (tokens(usage, "input_tokens") * p.input
                    + output * p.output
                    + tokens(usage, "cache_read_input_tokens") * p.cacheRead
                    + write5m * p.input * Pricing.cacheWrite5mMultiplier
                    + write1h * p.input * Pricing.cacheWrite1hMultiplier) / 1_000_000
            }
            let id = (obj["requestId"] as? String) ?? (message["id"] as? String) ?? UUID().uuidString
            entries.append(Entry(key: "\(id)#\(Int(output))", day: dayFormatter.string(from: date), cost: cost))
        }
        return entries
    }
}

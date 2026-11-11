// Run with ./test.sh. Plain asserts, no XCTest needed.
import Foundation

var failures = 0
func check(_ condition: Bool, _ message: String) {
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
          cache5m: Int = 0, cache1h: Int = 0, extra: String = "") -> String {
    """
    {"type":"assistant","requestId":"\(request)","timestamp":"\(stamp)","message":{"model":"\(model)","usage":{"input_tokens":\(input),"output_tokens":\(output),"cache_read_input_tokens":\(cacheRead),"cache_creation_input_tokens":\(cache5m + cache1h),"cache_creation":{"ephemeral_5m_input_tokens":\(cache5m),"ephemeral_1h_input_tokens":\(cache1h)}\(extra)}}}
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

// Missing folder.
check(!scanner.summary(logsFolder: root.appendingPathComponent("nope")).logsFolderFound, "missing folder reported")

print(failures == 0 ? "All checks passed." : "\(failures) check(s) failed.")
exit(failures == 0 ? 0 : 1)

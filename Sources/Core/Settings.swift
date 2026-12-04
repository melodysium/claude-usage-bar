import Foundation

/// Machine-local options (the logs folder), persisted in UserDefaults. Everything that travels with an exported
/// configuration is in `ConfigStore`.
enum Settings {
    static let changed = Notification.Name("ClaudeUsageBarSettingsChanged")

    /// Anything outside this range (or NaN/infinite) is rejected, so a typo can't break the pie or the percentage.
    static let limitRange = 0.01...1_000_000_000.0
    static func isValidLimit(_ value: Double) -> Bool { value.isFinite && limitRange.contains(value) }
        static let refreshChoices: [(label: String, seconds: TimeInterval)] = [
        ("30 seconds", 30), ("1 minute", 60), ("5 minutes", 300), ("15 minutes", 900),
    ]

    private static let defaults = UserDefaults.standard
    private enum Key {
        static let logs = "logsFolder"
    }

    /// The choices an element's "show cents below" can take: amounts under it show cents ($12.34), the rest round to
    /// whole dollars ($123). 0 never shows cents and ∞ always does.
    static let centsBelowChoices: [Double] = [0, 1, 10, 100, 1000, .infinity]
    static let defaultCentsBelowIndex = 3

    /// A folder chosen by the user, or nil to use the default.
    static var customLogsFolder: String? {
        get { defaults.string(forKey: Key.logs) }
        set {
            if let v = newValue, !v.isEmpty { defaults.set(v, forKey: Key.logs) } else { defaults.removeObject(forKey: Key.logs) }
            announce()
        }
    }

    /// Custom folder, else `$CLAUDE_CONFIG_DIR/projects`, else `~/.claude/projects`.
    static var logsFolder: URL {
        if let custom = customLogsFolder { return URL(fileURLWithPath: (custom as NSString).expandingTildeInPath) }
        if let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !dir.isEmpty {
            return URL(fileURLWithPath: dir).appendingPathComponent("projects")
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
    }

    static func refreshDescription(_ seconds: TimeInterval) -> String {
        refreshChoices.first { $0.seconds == seconds }?.label ?? "\(Int(seconds)) seconds"
    }

    static let claudeUsageURL = URL(string: "https://claude.ai/settings/usage")!
    static let consoleUsageURL = URL(string: "https://platform.claude.com/usage")!
    static let sourceURL = URL(string: "https://github.com/melodysium/claude-usage-bar")!

    private static func announce() {
        NotificationCenter.default.post(name: changed, object: nil)
    }
}

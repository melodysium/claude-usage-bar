import Foundation

/// User-configurable options, persisted in UserDefaults.
enum Settings {
    static let changed = Notification.Name("ClaudeUsageBarSettingsChanged")

    static let suggestedLimit = 100.0
    /// Anything outside this range (or NaN/infinite) is rejected, so a typo can't break the pie or the percentage.
    static let limitRange = 0.01...1_000_000_000.0
    static func isValidLimit(_ value: Double) -> Bool { value.isFinite && limitRange.contains(value) }
    static let defaultRefreshSeconds: TimeInterval = 60
    static let refreshChoices: [(label: String, seconds: TimeInterval)] = [
        ("30 seconds", 30), ("1 minute", 60), ("5 minutes", 300), ("15 minutes", 900),
    ]

    private static let defaults = UserDefaults.standard
    private enum Key {
        static let limit = "monthlyLimit"
        static let refresh = "refreshSeconds"
        static let logs = "logsFolder"
        static let cents = "showCents"
    }

    /// Whether dollar amounts show cents ($12.34) or round to whole dollars ($12). On unless turned off.
    static var showCents: Bool {
        get { defaults.object(forKey: Key.cents) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.cents); announce() }
    }

    /// False until the user has saved a monthly cap once (the app then opens Settings).
    static var isConfigured: Bool { defaults.object(forKey: Key.limit) != nil }

    static var monthlyLimit: Double {
        get {
            let v = defaults.double(forKey: Key.limit)
            return isValidLimit(v) ? v : suggestedLimit
        }
        set {
            guard isValidLimit(newValue) else { return }
            defaults.set(newValue, forKey: Key.limit)
            announce()
        }
    }

    static var refreshSeconds: TimeInterval {
        get {
            let v = defaults.double(forKey: Key.refresh)
            return v >= 10 ? v : defaultRefreshSeconds
        }
        set { defaults.set(newValue, forKey: Key.refresh); announce() }
    }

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

    static var refreshDescription: String {
        refreshChoices.first { $0.seconds == refreshSeconds }?.label ?? "\(Int(refreshSeconds)) seconds"
    }

    static let claudeUsageURL = URL(string: "https://claude.ai/settings/usage")!
    static let consoleUsageURL = URL(string: "https://platform.claude.com/usage")!
    static let sourceURL = URL(string: "https://github.com/melodysium/claude-usage-bar")!

    private static func announce() {
        NotificationCenter.default.post(name: changed, object: nil)
    }
}

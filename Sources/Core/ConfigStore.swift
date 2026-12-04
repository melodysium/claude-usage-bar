import Foundation

/// Holds the `Config` and persists it as the same JSON that export and import use. This is the only writer of the
/// stored config, and `commit` is its only write: one write and one notification per call, with the complete new
/// config visible to observers. Everything that changes the config (the editor, import, paste, reset, presets, the
/// welcome panel) goes through it, on the main thread.
///
/// The legacy keys of earlier builds (`monthlyLimit`, `refreshSeconds`, `centsBelowIndex`) are never read, written or
/// deleted here.
final class ConfigStore {
    /// Posted after every commit, with the store as the object. Distinct from `Settings.changed`.
    static let changed = Notification.Name("ClaudeUsageBarConfigChanged")
    /// The UserDefaults key holding the config as JSON text.
    static let defaultsKey = "menuBarConfig"

    enum Status: Equatable {
        /// Nothing is stored: first launch. `current` is the default and nothing has been written.
        case absent
        /// A valid config is stored and is `current`.
        case stored
        /// Something is stored but it is not a valid config (corrupt, or written by another version). `current` is the
        /// default, and the stored text stays exactly as it is until the first `commit` replaces it.
        case invalid
    }

    enum ApplyOutcome: Equatable {
        /// The plan's config was committed.
        case applied
        /// `current` is no longer what the plan was computed from. Nothing was written; compute a new plan.
        case stale
        /// The plan has problems and so no config. Nothing was written.
        case rejected
    }

    private let defaults: UserDefaults
    private let notifications: NotificationCenter

    /// Always a valid config: the default when nothing usable is stored.
    private(set) var current: Config
    private(set) var status: Status

    /// Reads, never writes.
    init(defaults: UserDefaults = .standard, notifications: NotificationCenter = .default) {
        self.defaults = defaults
        self.notifications = notifications
        guard let stored = defaults.object(forKey: Self.defaultsKey) else {
            current = .default
            status = .absent
            return
        }
        if let text = stored as? String, let config = ConfigCodec.parse(text, current: .default).config {
            current = config
            status = .stored
        } else {
            current = .default
            status = .invalid
        }
    }

    /// Replaces the whole config: one write, one notification. Main thread only.
    func commit(_ config: Config) {
        dispatchPrecondition(condition: .onQueue(.main))
        defaults.set(ConfigCodec.emit(config), forKey: Self.defaultsKey)
        current = config
        status = .stored
        notifications.post(name: Self.changed, object: self)
    }

    /// Reads configuration text against `current`. Changes nothing.
    func plan(for text: String) -> ImportResult { ConfigCodec.parse(text, current: current) }

    /// Reads configuration bytes against `current`. Changes nothing.
    func plan(for data: Data) -> ImportResult { ConfigCodec.parse(data, current: current) }

    /// Commits a plan as one commit if it has no problems and `current` is still what it was computed from.
    @discardableResult
    func apply(_ plan: ImportResult) -> ApplyOutcome {
        guard let config = plan.config else { return .rejected }
        guard plan.base == current else { return .stale }
        commit(config)
        return .applied
    }
}

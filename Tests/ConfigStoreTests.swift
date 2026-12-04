import Foundation

/// A UserDefaults that records which keys are written and removed, so a check can count writes.
final class CountingDefaults: UserDefaults {
    private(set) var writes: [String] = []
    private(set) var removals: [String] = []
    override func set(_ value: Any?, forKey defaultName: String) {
        writes.append(defaultName)
        super.set(value, forKey: defaultName)
    }
    override func removeObject(forKey defaultName: String) {
        removals.append(defaultName)
        super.removeObject(forKey: defaultName)
    }
    func resetCounts() { writes = []; removals = [] }
    func configWrites() -> Int { writes.filter { $0 == ConfigStore.defaultsKey }.count }
}

/// Runs `body` with defaults backed by a file in a throwaway temporary folder (a suite name that is an absolute path),
/// so the checks never touch the real defaults or leave files in ~/Library/Preferences. The folder is removed afterwards.
func withTestDefaults(_ body: (CountingDefaults) -> Void) {
    let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("claude-usage-bar-tests-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let name = folder.appendingPathComponent("defaults").path
    let defaults = CountingDefaults(suiteName: name)!
    body(defaults)
    defaults.removePersistentDomain(forName: name)
    try? FileManager.default.removeItem(at: folder)
}

/// Records what each notification sees: the store's config and the stored text at the moment it was posted.
final class StoreObserver {
    private(set) var configs: [Config] = []
    private(set) var storedTexts: [String?] = []
    private var token: NSObjectProtocol?
    private let center: NotificationCenter
    init(center: NotificationCenter, store: ConfigStore, defaults: UserDefaults) {
        self.center = center
        token = center.addObserver(forName: ConfigStore.changed, object: store, queue: nil) { [unowned self] _ in
            configs.append(store.current)
            storedTexts.append(defaults.string(forKey: ConfigStore.defaultsKey))
        }
    }
    deinit { if let token { center.removeObserver(token) } }
    var count: Int { configs.count }
}

func testConfigStore() {
    let key = ConfigStore.defaultsKey
    check(key == "menuBarConfig" && ConfigStore.changed != Settings.changed, "the store has its own key and notification name")

    var other = Config.default
    other.settings = PortableSettings(budgets: Budgets(monthly: 100, weekly: 20, daily: 5), weekStart: .friday, refreshSeconds: 300)
    other.menuBar = MenuBar()
    other.menuBar.add(fullyLoaded(.ring, .month))

    // MARK: states at launch
    withTestDefaults { defaults in
        let center = NotificationCenter()
        let store = ConfigStore(defaults: defaults, notifications: center)
        let observer = StoreObserver(center: center, store: store, defaults: defaults)
        _ = store.current; _ = store.status; _ = store.plan(for: "{}")
        check(store.status == .absent && store.current == .default, "with nothing stored the status is absent and the config is the default")
        check(defaults.object(forKey: key) == nil && defaults.writes.isEmpty && defaults.removals.isEmpty && observer.count == 0,
              "creating and reading an absent store writes nothing, removes nothing and posts nothing")
    }

    for (label, stored) in [("garbage", "not json at all"), ("a newer version", "{\"version\":2}"), ("an empty string", ""),
                            ("a document with a problem", "{\"settings\":{\"refreshSeconds\":1}}"), ("an array", "[]")] {
        withTestDefaults { defaults in
            defaults.set(stored, forKey: key)
            defaults.resetCounts()
            let center = NotificationCenter()
            let store = ConfigStore(defaults: defaults, notifications: center)
            let observer = StoreObserver(center: center, store: store, defaults: defaults)
            check(store.status == .invalid && store.current == .default, "a stored string that is \(label) is invalid and the config is the default")
            _ = store.current; _ = store.status
            defaults.set("unrelated", forKey: "someOtherKey")
            defaults.set(5, forKey: "refreshSeconds")
            _ = store.plan(for: "{}")
            check(defaults.string(forKey: key) == stored && defaults.configWrites() == 0 && defaults.removals.isEmpty && observer.count == 0,
                  "an invalid stored string (\(label)) stays byte-identical through init, reads and unrelated changes")
            check(ConfigStore(defaults: defaults, notifications: center).status == .invalid, "a second store over an invalid string (\(label)) is invalid too")
            store.commit(other)
            check(defaults.string(forKey: key) == ConfigCodec.emit(other) && store.status == .stored && store.current == other && observer.count == 1,
                  "the first commit replaces an invalid stored string (\(label))")
        }
    }
    withTestDefaults { defaults in
        defaults.set(Data("{}".utf8), forKey: key)
        check(ConfigStore(defaults: defaults).status == .invalid, "stored data that is not a string is invalid")
        defaults.set(42, forKey: key)
        check(ConfigStore(defaults: defaults).status == .invalid, "a stored number is invalid")
    }
    withTestDefaults { defaults in
        let text = ConfigCodec.emit(other).replacingOccurrences(of: "\"version\": 1,", with: "\"version\": 1,\n  \"note\": \"hi\",")
        defaults.set(text, forKey: key)
        defaults.resetCounts()
        let store = ConfigStore(defaults: defaults)
        check(store.status == .stored && store.current == other && defaults.writes.isEmpty && defaults.string(forKey: key) == text,
              "a valid stored config, even with an unknown key, is read without being rewritten")
    }
    withTestDefaults { defaults in
        defaults.set("{}", forKey: key)
        check(ConfigStore(defaults: defaults).status == .stored && ConfigStore(defaults: defaults).current == .default, "a stored empty document is a stored default config")
    }

    // MARK: legacy keys
    withTestDefaults { defaults in
        defaults.set(50.0, forKey: "monthlyLimit")
        defaults.set(120.0, forKey: "refreshSeconds")
        defaults.set(2, forKey: "centsBelowIndex")
        defaults.set("/tmp/logs", forKey: "logsFolder")
        defaults.resetCounts()
        let store = ConfigStore(defaults: defaults)
        check(store.status == .absent && store.current == .default, "legacy keys alone do not make a config: it is still first launch")
        store.commit(other)
        check(defaults.writes == [key] && defaults.removals.isEmpty, "a commit writes the config key and nothing else, and removes nothing")
        check(defaults.object(forKey: "monthlyLimit") as? Double == 50 && defaults.object(forKey: "refreshSeconds") as? Double == 120
              && defaults.object(forKey: "centsBelowIndex") as? Int == 2 && defaults.string(forKey: "logsFolder") == "/tmp/logs",
              "the legacy keys keep their values and types after a commit")
        check(store.current.settings.refreshSeconds == 300, "the legacy refreshSeconds does not leak into the config")
    }

    // MARK: one commit is one write and one notification
    withTestDefaults { defaults in
        let center = NotificationCenter()
        let store = ConfigStore(defaults: defaults, notifications: center)
        let observer = StoreObserver(center: center, store: store, defaults: defaults)
        store.commit(other)
        defaults.resetCounts()
        let before = store.current
        let plan = store.plan(for: """
        {"settings":{"budget":{"monthly":250,"weekly":null,"daily":9.5},"weekStart":"sunday","refreshSeconds":900},
         "menuBar":{"elements":[{"type":"pie","scope":"month","marker":"today"},{"type":"usage-text","scope":"day"}]}}
        """)
        check(plan.config != nil && plan.base == before, "the plan for a full import has a config and remembers its base")
        let outcome = store.apply(plan)
        let seen = observer.configs.last
        check(outcome == .applied && defaults.configWrites() == 1 && defaults.writes.count == 1 && observer.count == 2,
              "an import that changes budgets, week start, refresh and menu bar is one write and one notification")
        check(seen == plan.config && seen?.settings.budgets == Budgets(monthly: 250, weekly: nil, daily: 9.5) && seen?.settings.weekStart == .sunday
              && seen?.settings.refreshSeconds == 900 && seen?.menuBar.elements.count == 2, "the observer sees the complete new config, with every part already changed")
        check(observer.storedTexts.last == ConfigCodec.emit(plan.config!), "the stored text is already the new config when the notification arrives")
        check(seen != before && before.settings.budgets != seen?.settings.budgets && before.settings.weekStart != seen?.settings.weekStart
              && before.settings.refreshSeconds != seen?.settings.refreshSeconds && before.menuBar != seen?.menuBar, "the import changed all four parts")

        // A plain commit is also one write and one notification.
        defaults.resetCounts()
        store.commit(.default)
        check(defaults.configWrites() == 1 && defaults.writes.count == 1 && observer.count == 3 && observer.configs.last == .default, "a commit is one write and one notification")
    }

    // MARK: atomic import, warnings, stale plans
    withTestDefaults { defaults in
        let center = NotificationCenter()
        let store = ConfigStore(defaults: defaults, notifications: center)
        let observer = StoreObserver(center: center, store: store, defaults: defaults)
        store.commit(other)
        let storedText = defaults.string(forKey: key)
        defaults.resetCounts()

        let bad = store.plan(for: "{\"settings\":{\"weekStart\":\"sunday\"},\"menuBar\":{\"elements\":[{\"type\":\"pie\",\"scope\":\"year\"}]}}")
        check(bad.config == nil && bad.problems.count == 1, "an import with one problem has no config, even though the rest is valid")
        check(store.apply(bad) == .rejected && defaults.string(forKey: key) == storedText && defaults.writes.isEmpty && observer.count == 1 && store.current == other,
              "a plan with a problem changes nothing: the stored text is identical and no notification is posted")

        let warned = store.plan(for: "{\"surprise\":1,\"settings\":{\"weekStart\":\"sunday\",\"budget\":{\"monthly\":null}}}")
        check(warned.config != nil && warned.problems.isEmpty && warned.warnings.map { $0.path } == ["/surprise"], "an import with only warnings has a config")
        check(store.apply(warned) == .applied && defaults.configWrites() == 1 && observer.count == 2 && store.current.settings.weekStart == .sunday
              && store.current.settings.budgets == Budgets(weekly: 20, daily: 5) && store.current.menuBar == other.menuBar, "a warnings-only import applies as one commit and leaves absent groups unchanged")

        // A plan computed before another commit is stale.
        let old = store.plan(for: "{\"settings\":{\"weekStart\":\"monday\"}}")
        store.commit(other)
        defaults.resetCounts()
        let notificationsBefore = observer.count
        let storedBefore = defaults.string(forKey: key)
        check(store.apply(old) == .stale && defaults.writes.isEmpty && observer.count == notificationsBefore && defaults.string(forKey: key) == storedBefore && store.current == other,
              "a plan made before the config changed is stale: nothing is written and nothing is posted")
        let fresh = store.plan(for: "{\"settings\":{\"weekStart\":\"monday\"}}")
        check(store.apply(fresh) == .applied && store.current.settings.weekStart == .monday && defaults.configWrites() == 1, "recomputing a stale plan against the new config applies")

        // A plan whose base equals the config again is not stale, whatever happened in between.
        let toggled = store.plan(for: "{\"settings\":{\"weekStart\":\"tuesday\"}}")
        store.commit(other)
        store.commit(fresh.config!)
        check(store.apply(toggled) == .applied, "a plan is stale only when the config differs from its base")
    }

    // MARK: first commit from absent, and re-reading what was committed
    withTestDefaults { defaults in
        let center = NotificationCenter()
        let store = ConfigStore(defaults: defaults, notifications: center)
        let observer = StoreObserver(center: center, store: store, defaults: defaults)
        store.commit(.default)
        check(store.status == .stored && observer.count == 1 && defaults.configWrites() == 1 && defaults.string(forKey: key) == defaultConfigJSON,
              "committing the default from first launch stores the default config's JSON")
        store.commit(other)
        let reopened = ConfigStore(defaults: defaults)
        check(reopened.status == .stored && reopened.current == other && defaults.configWrites() == 2, "a new store over the committed text reads the same config without writing")
    }
}

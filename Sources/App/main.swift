import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let scanner = UsageScanner()
    private let queue = DispatchQueue(label: "claude-usage-bar.scan", qos: .utility)
    private let historyQueue = DispatchQueue(label: "claude-usage-bar.history", qos: .utility)
    private var historyInFlight = false
    private let store = ConfigStore()
    private lazy var actions = ConfigActions(store: store)
    private lazy var planHelper = PlanHelper(store: store)
    private lazy var settingsWindow: SettingsWindowController = SettingsWindowController(store: store, actions: actions,
                                                              editMenuBar: { [unowned self] in self.editorWindow.show() },
                                                              askAboutPlan: { [unowned self] in self.planHelper.start(button: $0) })
    private lazy var editorWindow: ElementEditorWindowController = ElementEditorWindowController(store: store,
                                                                  openBudget: { [unowned self] in self.settingsWindow.show(focusing: $0) })
    private lazy var welcomePanel = WelcomePanelController(store: store, actions: actions,
                                                           askAboutPlan: { [unowned self] button, before in self.planHelper.start(button: button, beforeHandover: before) }) { [weak self] scope in
        self?.settingsWindow.show(focusing: scope)
    }
    private lazy var aboutWindow = AboutWindowController(store: store)
    private lazy var historyWindow = HistoryWindowController(store: store)
    private var timer: Timer?
    private var timerInterval: TimeInterval = 0
    private var latest: UsageSummary?
    private var scanInFlight = false
    private var scanQueued = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        menu.delegate = self   // the dropdown is rebuilt just before it opens, never while it's showing
        item.menu = menu
        item.button?.image = StatusImage.make([ResolvedElement(
            type: .usageText, text: Resolve.pendingText, fill: 0, outlineOnly: false, todayFraction: 0, color: .menuBar,
            prefix: ResolvedLabel(text: "", usesElementColor: false), suffix: ResolvedLabel(text: "", usesElementColor: false),
            missingBudget: nil)])
        item.button?.setAccessibilityLabel("Claude usage")
        // The config and the machine-local settings (the logs folder) both change what a scan reads or what is drawn.
        for name in [ConfigStore.changed, Settings.changed] {
            NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged), name: name, object: nil)
        }
        // A change of the machine's time zone or locale changes what a scan means; don't wait for the next tick.
        for name in [NSNotification.Name.NSSystemTimeZoneDidChange, NSLocale.currentLocaleDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged), name: name, object: nil)
        }
        historyWindow.requestReload = { [weak self] in self?.loadHistory() }
        scheduleTimer()
        refresh()
        if store.status == .absent { welcomePanel.show() }   // first launch
    }

    /// Accessory apps show no menu bar of their own, but this makes Cmd+C/V/A/W work in our windows.
    private func installMainMenu() {
        let main = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String)]) {
            let submenu = NSMenu(title: title)
            for (name, action, key) in items { submenu.addItem(withTitle: name, action: action, keyEquivalent: key) }
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            holder.submenu = submenu
            main.addItem(holder)
        }
        add("App", [("Quit Claude Usage Bar", #selector(NSApplication.terminate(_:)), "q")])
        add("Edit", [("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                     ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")])
        add("Window", [("Close", #selector(NSWindow.performClose(_:)), "w")])
        NSApp.mainMenu = main
    }

    // MARK: Refreshing

    private func scheduleTimer() {
        timer?.invalidate()
        let interval = store.current.settings.refreshSeconds
        timerInterval = interval
        let t = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in self?.refresh() }
        t.tolerance = interval * 0.1
        timer = t
    }

    /// Editing elements, labels or budgets only redraws; a scan is repeated only when something it depends on changed.
    @objc private func settingsChanged() {
        if store.current.settings.refreshSeconds != timerInterval { scheduleTimer() }
        if scanInputs() != latest?.inputs { refresh() }
        render()
    }

    /// Scans on a background queue. Requests made while a scan runs are merged into one follow-up scan.
    @objc private func refresh() {
        if scanInFlight { scanQueued = true; return }
        scanInFlight = true
        let inputs = scanInputs()
        queue.async { [scanner, weak self] in
            let summary = scanner.summary(inputs)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.latest = summary
                self.scanInFlight = false
                self.render()
                // Something may have changed while this scan ran (the inputs it used can already be out of date).
                if self.scanQueued || self.scanInputs() != summary.inputs { self.scanQueued = false; self.refresh() }
            }
        }
    }

    /// Reads every log file for the history window. Runs only when that window asks, on its own queue
    /// with its own scanner, so the menu bar keeps refreshing and nothing is kept afterwards.
    private func loadHistory() {
        if historyInFlight { return }
        historyInFlight = true
        let folder = Settings.logsFolder
        historyQueue.async { [weak self] in
            let history = UsageScanner().history(logsFolder: folder)
            DispatchQueue.main.async {
                self?.historyInFlight = false
                self?.historyWindow.update(history)
            }
        }
    }

    // MARK: Rendering

    private func render() {
        guard let readings = currentReadings() else { return }
        let config = store.current
        let elements = Resolve.resolve(config.menuBar, readings: readings, budgets: config.settings.budgets)
        item.button?.image = StatusImage.make(elements)
        let summary = Descriptions.summary(config.menuBar, readings: readings)
        item.button?.toolTip = "Claude usage (estimated)" + (summary.isEmpty ? "" : ": " + summary)
        item.button?.setAccessibilityLabel("Claude usage, estimated" + (summary.isEmpty ? "" : ": " + summary))
    }

    /// What the latest scan says about each scope, under the current budgets, week start and time zone.
    private func currentReadings() -> Readings? {
        guard let s = latest else { return nil }
        return Readings.make(summary: s, budgets: store.current.settings.budgets,
                             timeZone: resolvedTimeZone(), firstWeekday: firstWeekday())
    }

    /// A fixed zone resolved now (the autoupdating one never compares unequal), so a change of the machine's zone is a changed input.
    private func resolvedTimeZone() -> TimeZone {
        TimeZone(identifier: TimeZone.autoupdatingCurrent.identifier) ?? .current
    }

    /// The chosen week start, or the machine's own when the setting follows the locale.
    private func firstWeekday() -> Int {
        store.current.settings.weekStart.weekday ?? Calendar.autoupdatingCurrent.firstWeekday
    }

    /// The machine's time zone, the week start and the config's refresh interval, read once per scan so a change of
    /// any of them rescans.
    private func scanInputs() -> ScanInputs {
        ScanInputs(logsFolder: Settings.logsFolder, timeZone: resolvedTimeZone(), firstWeekday: firstWeekday(),
                   refreshSeconds: store.current.settings.refreshSeconds)
    }

    func menuNeedsUpdate(_ menu: NSMenu) { rebuildMenu() }

    private func rebuildMenu() {
        menu.removeAllItems()
        let every = Settings.refreshDescription(store.current.settings.refreshSeconds)

        addInfo("Claude usage (estimated)", bold: true)
        if let s = latest, let readings = currentReadings() {
            if !s.logsFolderFound {
                addInfo("No Claude Code logs found at \(Settings.logsFolder.path)")
            }
            for line in Descriptions.dropdownLines(store.current.menuBar, readings: readings) { addInfo(line) }
            if s.unpricedMessages > 0 {
                addInfo("⚠︎ \(s.unpricedMessages) messages used models with no known price (counted as $0)")
            }
            let time = DateFormatter.localizedString(from: s.updated, dateStyle: .none, timeStyle: .short)
            addInfo("Updated \(time) · auto-refreshes every \(every)", dim: true)
        } else {
            addInfo("Calculating…")
        }
        if store.status == .invalid {
            addInfo("Saved settings couldn't be read, so defaults are in use until you change something.", dim: true)
        }
        addInfo("Local logs on this Mac only. See About.", dim: true)

        menu.addItem(.separator())
        addLink("Claude plan usage (claude.ai) ↗", Settings.claudeUsageURL)
        addLink("Claude API usage (Console) ↗", Settings.consoleUsageURL)
        addAction("Open Claude Code Logs Folder", #selector(openLogs))
        menu.addItem(.separator())
        addAction("Usage History…", #selector(openHistory), key: "h")

        menu.addItem(.separator())
        addAction("Refresh Now (auto every \(every))", #selector(refresh), key: "r")
        addAction("Settings…", #selector(openSettings), key: ",")
        addAction("About Claude Usage Bar", #selector(openAbout))
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func addInfo(_ text: String, bold: Bool = false, dim: Bool = false) {
        let m = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        m.isEnabled = false
        if bold || dim {
            m.attributedTitle = NSAttributedString(string: text, attributes: [
                .font: bold ? NSFont.boldSystemFont(ofSize: 13) : NSFont.systemFont(ofSize: 11),
                .foregroundColor: dim ? NSColor.secondaryLabelColor : NSColor.labelColor,
            ])
        }
        menu.addItem(m)
    }

    private func addAction(_ title: String, _ action: Selector, key: String = "") {
        let m = NSMenuItem(title: title, action: action, keyEquivalent: key)
        m.target = self
        menu.addItem(m)
    }

    private func addLink(_ title: String, _ url: URL) {
        let m = NSMenuItem(title: title, action: #selector(openLink(_:)), keyEquivalent: "")
        m.target = self
        m.representedObject = url
        menu.addItem(m)
    }

    // MARK: Actions

    @objc private func openLink(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { NSWorkspace.shared.open(url) }
    }
    @objc private func openLogs() { NSWorkspace.shared.open(Settings.logsFolder) }
    @objc private func openHistory() { historyWindow.show() }
    @objc private func openSettings() { settingsWindow.show() }
    @objc private func openAbout() { aboutWindow.show() }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()

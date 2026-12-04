import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let scanner = UsageScanner()
    private let queue = DispatchQueue(label: "claude-usage-bar.scan", qos: .utility)
    private let historyQueue = DispatchQueue(label: "claude-usage-bar.history", qos: .utility)
    private var historyInFlight = false
    private let settingsWindow = SettingsWindowController()
    private let aboutWindow = AboutWindowController()
    private let historyWindow = HistoryWindowController()
    private var timer: Timer?
    private var latest: UsageSummary?
    private var scanInFlight = false
    private var scanQueued = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        menu.delegate = self   // the dropdown is rebuilt just before it opens, never while it's showing
        item.menu = menu
        item.button?.image = StatusImage.make(fraction: 0, text: "…")
        item.button?.setAccessibilityLabel("Claude usage")
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged),
                                               name: Settings.changed, object: nil)
        historyWindow.requestReload = { [weak self] in self?.loadHistory() }
        scheduleTimer()
        refresh()
        if !Settings.isConfigured { settingsWindow.show() }   // first launch: ask for the cap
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
        let interval = Settings.refreshSeconds
        let t = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in self?.refresh() }
        t.tolerance = interval * 0.1
        timer = t
    }

    @objc private func settingsChanged() {
        scheduleTimer()
        refresh()
        render()   // the cap may have changed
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
                if self.scanQueued { self.scanQueued = false; self.refresh() }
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
        guard let s = latest else { return }
        let limit = Settings.monthlyLimit
        let budget = todayBudget(s)
        // The pie is colored by the month's pace against the monthly limit, the text by today against today's budget.
        let monthRatio = Budget.monthRatio(limit: limit, month: s.month, now: s.updated, calendar: currentCalendar())
        let todayFraction = Budget.isTodayNotable(today: s.today, month: s.month) ? s.today / limit : 0
        item.button?.image = StatusImage.make(fraction: s.month / limit, todayFraction: todayFraction,
                                              pieColor: Budget.color(ratio: monthRatio),
                                              textColor: Budget.color(ratio: Budget.ratio(spend: s.today, budget: budget)),
                                              text: Format.dollars(s.today, centsBelow: Settings.centsBelow))
        let summary = "\(Format.dollars(s.today, centsBelow: Settings.centsBelow)) today (budget \(Format.dollars(budget, centsBelow: Settings.centsBelow))), "
            + "\(Format.dollars(s.month, centsBelow: Settings.centsBelow)) of \(Format.dollars(limit, centsBelow: Settings.centsBelow)) this month"
        item.button?.toolTip = "Claude usage (estimated): " + summary
        item.button?.setAccessibilityLabel("Claude usage, estimated: " + summary)
    }

    /// What today may cost to stay on track for the monthly cap. Today's color in the menu bar compares against this.
    private func todayBudget(_ s: UsageSummary) -> Double {
        Budget.today(limit: Settings.monthlyLimit, today: s.today, month: s.month, now: s.updated, calendar: currentCalendar())
    }

    /// The machine's own time zone and first weekday, read once per scan so a change of either rescans.
    private func scanInputs() -> ScanInputs {
        // A fixed zone resolved now (the autoupdating one never compares unequal), so a change of the machine's zone is a changed input.
        ScanInputs(logsFolder: Settings.logsFolder,
                   timeZone: TimeZone(identifier: TimeZone.autoupdatingCurrent.identifier) ?? .current,
                   firstWeekday: Calendar.autoupdatingCurrent.firstWeekday, refreshSeconds: Settings.refreshSeconds)
    }

    private func currentCalendar() -> Calendar {
        Periods.calendar(timeZone: .autoupdatingCurrent)
    }

    func menuNeedsUpdate(_ menu: NSMenu) { rebuildMenu() }

    private func rebuildMenu() {
        menu.removeAllItems()
        let limit = Settings.monthlyLimit

        addInfo("Claude usage (estimated)", bold: true)
        if let s = latest {
            if !s.logsFolderFound {
                addInfo("No Claude Code logs found at \(Settings.logsFolder.path)")
            }
            let percent = min((s.month / limit * 100).rounded(), 9999)
            addInfo("Today: \(Format.dollars(s.today, centsBelow: Settings.centsBelow)) (budget \(Format.dollars(todayBudget(s), centsBelow: Settings.centsBelow)) to stay on track)")
            addInfo("This month: \(Format.dollars(s.month, centsBelow: Settings.centsBelow)) of \(Format.dollars(limit, centsBelow: Settings.centsBelow)) (\(Int(percent))%)")
            if s.unpricedMessages > 0 {
                addInfo("⚠︎ \(s.unpricedMessages) messages used models with no known price (counted as $0)")
            }
            let time = DateFormatter.localizedString(from: s.updated, dateStyle: .none, timeStyle: .short)
            addInfo("Updated \(time) · auto-refreshes every \(Settings.refreshDescription)", dim: true)
        } else {
            addInfo("Calculating…")
        }
        addInfo("Local logs on this Mac only. See About.", dim: true)

        menu.addItem(.separator())
        addLink("Claude plan usage (claude.ai) ↗", Settings.claudeUsageURL)
        addLink("Claude API usage (Console) ↗", Settings.consoleUsageURL)
        addAction("Open Claude Code Logs Folder", #selector(openLogs))
        menu.addItem(.separator())
        addAction("Usage History…", #selector(openHistory), key: "h")

        menu.addItem(.separator())
        addAction("Refresh Now (auto every \(Settings.refreshDescription))", #selector(refresh), key: "r")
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

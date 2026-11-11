import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let scanner = UsageScanner()
    private let queue = DispatchQueue(label: "claude-usage-bar.scan", qos: .utility)
    private let settingsWindow = SettingsWindowController()
    private let aboutWindow = AboutWindowController()
    private var timer: Timer?
    private var latest: UsageSummary?

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.menu = menu
        item.button?.image = StatusImage.make(fraction: 0, text: "…")
        rebuildMenu()
        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged),
                                               name: Settings.changed, object: nil)
        scheduleTimer()
        refresh()
        if !Settings.isConfigured { settingsWindow.show() }   // first launch: ask for the cap
    }

    // MARK: Refreshing

    private func scheduleTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: Settings.refreshSeconds, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    @objc private func settingsChanged() {
        scheduleTimer()
        refresh()
    }

    @objc private func refresh() {
        let folder = Settings.logsFolder
        queue.async { [scanner, weak self] in
            let summary = scanner.summary(logsFolder: folder)
            DispatchQueue.main.async {
                self?.latest = summary
                self?.render()
            }
        }
    }

    // MARK: Rendering

    private func render() {
        guard let s = latest else { return }
        let limit = Settings.monthlyLimit
        item.button?.image = StatusImage.make(fraction: s.month / limit, text: Format.dollars(s.today))
        item.button?.toolTip = "Claude usage (estimated): \(Format.dollars(s.today)) today, "
            + "\(Format.dollars(s.month)) of \(Format.dollars(limit)) this month"
        rebuildMenu()
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        let limit = Settings.monthlyLimit

        addInfo("Claude usage (estimated)", bold: true)
        if let s = latest {
            if !s.logsFolderFound {
                addInfo("No Claude Code logs found at \(Settings.logsFolder.path)")
            }
            addInfo("Today: \(String(format: "$%.2f", s.today))")
            addInfo("This month: \(String(format: "$%.2f", s.month)) of \(String(format: "$%.0f", limit)) "
                    + "(\(Int((s.month / limit * 100).rounded()))%)")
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
    @objc private func openSettings() { settingsWindow.show() }
    @objc private func openAbout() { aboutWindow.show() }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()

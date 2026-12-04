import AppKit

final class AboutWindowController: NSObject {
    private let store: ConfigStore
    private var window: NSWindow?
    private var textView = NSTextView()

    init(store: ConfigStore) {
        self.store = store
        super.init()
    }

    func show() {
        if window == nil { build() }
        textView.textStorage?.setAttributedString(content())
        bringToFront()
        window?.makeKeyAndOrderFront(nil)
    }

    private func build() {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        textView = scroll.documentView as! NSTextView
        textView.isEditable = false
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 8, height: 8)
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let reveal = NSButton(title: "Reveal App in Finder", target: self, action: #selector(revealApp))
        let logs = NSButton(title: "Open Logs Folder", target: self, action: #selector(openLogs))
        let close = NSButton(title: "Close", target: self, action: #selector(closeWindow))
        close.keyEquivalent = "\r"
        let spacer = NSView()
        spacer.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        let buttons = NSStackView(views: [reveal, logs, spacer, close])
        buttons.distribution = .fill   // lets the spacer push Close to the right edge
        buttons.translatesAutoresizingMaskIntoConstraints = false

        let root = NSView()
        root.addSubview(scroll)
        root.addSubview(buttons)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            scroll.bottomAnchor.constraint(equalTo: buttons.topAnchor, constant: -10),
            buttons.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            buttons.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            buttons.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),
            root.widthAnchor.constraint(equalToConstant: 520),
            root.heightAnchor.constraint(equalToConstant: 560),
        ])

        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "About Claude Usage Bar"
        w.isReleasedWhenClosed = false
        w.contentView = root
        w.center()
        window = w
    }

    // MARK: Content

    private func content() -> NSAttributedString {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev build"
        let domain = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName
        let prefs = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/\(domain).plist").path
        let appPath = Bundle.main.bundlePath

        let out = NSMutableAttributedString()
        func add(_ text: String, _ font: NSFont = .systemFont(ofSize: 12), color: NSColor = .labelColor,
                 link: URL? = nil, space: CGFloat = 0) {
            let style = NSMutableParagraphStyle()
            style.paragraphSpacing = space
            var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
            if let link = link { attrs[.link] = link }
            out.append(NSAttributedString(string: text, attributes: attrs))
        }
        func heading(_ text: String) { add("\n" + text + "\n", .boldSystemFont(ofSize: 12), space: 4) }
        func linkLine(_ text: String, _ url: URL) { add(text, link: url); add("\n") }

        add("Claude Usage Bar\n", .boldSystemFont(ofSize: 20))
        add("Version \(version)\n", color: .secondaryLabelColor, space: 6)
        add("A tiny, unofficial menu bar gauge for your Claude Code spend. "
            + "Not affiliated with or endorsed by Anthropic.\n")

        heading("HOW IT WORKS")
        add("• Claude Code records every request's token counts in log files on this Mac.\n"
            + "• Every \(Settings.refreshDescription(store.current.settings.refreshSeconds)), this app reads those files, multiplies the tokens by "
            + "Anthropic's public list prices, and adds it up.\n"
            + "• The menu bar shows the totals you choose (today's and this month's by default). "
            + "Budgets you set in Settings… let it fill and color against them.\n"
            + "• It makes no network requests and never touches credentials or your account. "
            + "It only reads those local log files. (The links below open in your browser.)\n")

        heading("HOW ACCURATE IS IT?")
        add("These are estimates, a gauge rather than an invoice:\n"
            + "• Only usage logged on this Mac counts: not other computers, chats on claude.ai, or other apps.\n"
            + "• Prices were last reviewed \(Pricing.lastReviewed). Fast mode, US-only inference and Haiku 5.5's "
            + "long-prompt tier are included; discounts, credits, batch pricing and per-search fees are not.\n"
            + "• \"This month\" and \"today\" follow your Mac's calendar and time zone.\n"
            + "For official numbers, check:\n")
        linkLine("→ Claude plan usage (claude.ai/settings/usage)", Settings.claudeUsageURL)
        linkLine("→ Claude API usage in the Console (platform.claude.com/usage)", Settings.consoleUsageURL)

        heading("WHERE THINGS LIVE")
        add("App: \(appPath)\nReading logs from: \(Settings.logsFolder.path)\nSettings file: \(prefs)\n")
        add("(Launched from Finder or at login, the app doesn't see shell variables such as CLAUDE_CONFIG_DIR. "
            + "Use Settings… to pick a different logs folder.)\n", .systemFont(ofSize: 11), color: .secondaryLabelColor)

        heading("SOURCE")
        linkLine("github.com/melodysium/claude-usage-bar (MIT license)", Settings.sourceURL)
        return out
    }

    // MARK: Actions

    @objc private func revealApp() { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
    @objc private func openLogs() { NSWorkspace.shared.open(Settings.logsFolder) }
    @objc private func closeWindow() { window?.close() }
}

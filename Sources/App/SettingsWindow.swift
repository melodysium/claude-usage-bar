import AppKit
import ServiceManagement

final class SettingsWindowController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private let store: ConfigStore
    private var window: NSWindow?
    private let budgetScopes: [Scope] = [.month, .week, .day]
    private var budgetFields: [Scope: NSTextField] = [:]
    private let weekStartPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let refreshPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let logsLabel = NSTextField(labelWithString: "")
    private let loginCheckbox = NSButton(checkboxWithTitle: "Launch at login", target: nil, action: nil)
    private let numberFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = .current
        f.maximumFractionDigits = 2
        f.isLenient = true
        return f
    }()

    init(store: ConfigStore) {
        self.store = store
        super.init()
        // An import, a reset or a preset changes the config from elsewhere; keep an open window truthful.
        NotificationCenter.default.addObserver(forName: ConfigStore.changed, object: nil, queue: .main) { [weak self] _ in
            if self?.window?.isVisible == true { self?.syncControls() }
        }
    }

    func show() {
        if window == nil { build() }
        syncControls()
        bringToFront()
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: Layout

    private func build() {
        var budgetRows: [[NSView]] = []
        for scope in budgetScopes {
            let field = NSTextField()
            field.alignment = .right
            field.placeholderString = "not set"
            field.delegate = self
            field.widthAnchor.constraint(equalToConstant: 90).isActive = true
            budgetFields[scope] = field
            budgetRows.append([Self.label("\(Self.name(of: scope)) budget (USD)"), field])
        }
        let budgetNote = Self.note(
            "Optional. Elements fill and change color against these; leave one empty if you don't need it. "
            + "A week or day with no budget of its own uses what is left of the next larger one. "
            + "Find your own plan usage at ",
            link: ("claude.ai/settings/usage", Settings.claudeUsageURL))

        weekStartPopup.addItems(withTitles: WeekStart.allCases.map { $0 == .locale ? "System default" : $0.rawValue.capitalized })
        weekStartPopup.target = self
        weekStartPopup.action = #selector(weekStartChanged)

        refreshPopup.addItems(withTitles: Settings.refreshChoices.map { $0.label })
        refreshPopup.target = self
        refreshPopup.action = #selector(refreshChanged)

        logsLabel.lineBreakMode = .byTruncatingMiddle
        logsLabel.widthAnchor.constraint(equalToConstant: 200).isActive = true
        let choose = NSButton(title: "Choose…", target: self, action: #selector(chooseLogs))
        let reset = NSButton(title: "Reset", target: self, action: #selector(resetLogs))
        let logsRow = NSStackView(views: [logsLabel, choose, reset])
        logsRow.spacing = 8

        loginCheckbox.target = self
        loginCheckbox.action = #selector(loginChanged)
        loginCheckbox.isEnabled = Bundle.main.bundleURL.pathExtension == "app"

        let logsNote = Self.note("Where Claude Code stores its session logs. Reset uses the default location.")

        let grid = NSGridView(views: budgetRows + [
            [NSGridCell.emptyContentView, budgetNote],
            [Self.label("Week starts on"), weekStartPopup],
            [Self.label("Refresh every"), refreshPopup],
            [Self.label("Claude Code logs"), logsRow],
            [NSGridCell.emptyContentView, logsNote],
            [NSGridCell.emptyContentView, loginCheckbox],
        ])
        grid.rowSpacing = 10
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing
        grid.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            grid.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            grid.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
        ])

        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Claude Usage Bar Settings"
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.contentView = content
        content.layoutSubtreeIfNeeded()
        w.setContentSize(content.fittingSize)
        w.center()
        window = w
    }

    private static func name(of scope: Scope) -> String {
        switch scope {
        case .day: return "Daily"
        case .week: return "Weekly"
        case .month: return "Monthly"
        }
    }

    private static func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }

    private static func note(_ text: String, link: (String, URL)? = nil) -> NSTextField {
        let attributed = NSMutableAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor,
        ])
        if let (title, url) = link {
            attributed.append(NSAttributedString(string: title, attributes: [
                .font: NSFont.systemFont(ofSize: 11), .link: url,
            ]))
        }
        let field = NSTextField(wrappingLabelWithString: "")
        field.attributedStringValue = attributed
        field.allowsEditingTextAttributes = true
        field.isSelectable = true
        field.preferredMaxLayoutWidth = 300
        return field
    }

    // MARK: State

    private func syncControls() {
        let settings = store.current.settings
        for scope in budgetScopes {
            budgetFields[scope]?.stringValue = settings.budgets.amount(for: scope)
                .flatMap { numberFormatter.string(from: NSNumber(value: $0)) } ?? ""
        }
        weekStartPopup.selectItem(at: WeekStart.allCases.firstIndex(of: settings.weekStart) ?? 0)
        refreshPopup.selectItem(at: Settings.refreshChoices.firstIndex { $0.seconds == settings.refreshSeconds } ?? 1)
        logsLabel.stringValue = Settings.logsFolder.path
        let login = SMAppService.mainApp.status
        loginCheckbox.state = (login == .enabled || login == .requiresApproval) ? .on : .off
    }

    /// Edits the config and commits it if anything changed. Every edit made here goes through the store.
    private func change(_ edit: (inout Config) -> Void) {
        var config = store.current
        edit(&config)
        if config != store.current { store.commit(config) }
    }

    /// An empty field clears the budget; a number outside the valid range snaps back to the saved value.
    private func commitBudget(_ scope: Scope) {
        guard let field = budgetFields[scope] else { return }
        let cleaned = field.stringValue.replacingOccurrences(of: "$", with: "").trimmingCharacters(in: .whitespaces)
        var amount: Double?
        if !cleaned.isEmpty {
            guard let value = numberFormatter.number(from: cleaned)?.doubleValue, Settings.isValidLimit(value) else {
                syncControls()
                return
            }
            amount = value
        }
        change { config in
            switch scope {
            case .month: config.settings.budgets.monthly = amount
            case .week: config.settings.budgets.weekly = amount
            case .day: config.settings.budgets.daily = amount
            }
        }
        syncControls()
    }

    @objc private func weekStartChanged() {
        let index = weekStartPopup.indexOfSelectedItem
        if WeekStart.allCases.indices.contains(index) { change { $0.settings.weekStart = WeekStart.allCases[index] } }
    }

    @objc private func refreshChanged() {
        let index = refreshPopup.indexOfSelectedItem
        if index >= 0 { change { $0.settings.refreshSeconds = Settings.refreshChoices[index].seconds } }
    }

    @objc private func chooseLogs() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = Settings.logsFolder
        panel.message = "Choose the folder containing Claude Code's project logs"
        panel.begin { [weak self] response in
            if response == .OK, let url = panel.url { Settings.customLogsFolder = url.path }
            self?.syncControls()
        }
    }

    @objc private func resetLogs() {
        Settings.customLogsFolder = nil
        syncControls()
    }

    @objc private func loginChanged() {
        if loginCheckbox.state == .on, Bundle.main.bundlePath.contains("/build/") {
            let alert = NSAlert()
            alert.messageText = "Move the app first"
            alert.informativeText = "This copy is inside a build folder. Drag \"Claude Usage Bar.app\" to ~/Applications "
                + "(or /Applications), open it from there, then turn this on, so the login item doesn't break "
                + "when you rebuild."
            alert.runModal()
            syncControls()
            return
        }
        do {
            if loginCheckbox.state == .on {
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .requiresApproval {
                    let alert = NSAlert()
                    alert.messageText = "Approve the login item"
                    alert.informativeText = "macOS needs your OK: System Settings → General → Login Items."
                    alert.addButton(withTitle: "Open Login Items")
                    alert.addButton(withTitle: "Later")
                    if alert.runModal() == .alertFirstButtonReturn { SMAppService.openSystemSettingsLoginItems() }
                }
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "Couldn't change the login item"
            alert.runModal()
        }
        syncControls()
    }

    // MARK: Delegates

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField, let scope = budgetScopes.first(where: { budgetFields[$0] === field }) else { return }
        commitBudget(scope)
    }

    func windowWillClose(_ notification: Notification) {
        window?.makeFirstResponder(nil)   // commits a half-typed budget
        // Closing the first-launch window accepts the defaults, so the app doesn't keep asking.
        if store.status == .absent { store.commit(store.current) }
    }
}

import AppKit
import ServiceManagement

final class SettingsWindowController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private let store: ConfigStore
    private let actions: ConfigActions
    private let editMenuBar: () -> Void
    /// Starts "Ask Claude about my plan" from the given button, which shows the wait.
    private let askAboutPlan: (NSButton) -> Void
    private var window: NSWindow?
    private let budgetScopes: [Scope] = [.month, .week, .day]
    private var budgetFields: [Scope: NSTextField] = [:]
    private let weekStartPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let refreshPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let logsLabel = NSTextField(labelWithString: "")
    private let presetsButton = NSPopUpButton(frame: .zero, pullsDown: true)
    private let loginCheckbox = NSButton(checkboxWithTitle: "Launch at login", target: nil, action: nil)
    private let numberFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = .current
        f.maximumFractionDigits = 2
        f.isLenient = true
        return f
    }()

    init(store: ConfigStore, actions: ConfigActions, editMenuBar: @escaping () -> Void,
         askAboutPlan: @escaping (NSButton) -> Void) {
        self.store = store
        self.actions = actions
        self.editMenuBar = editMenuBar
        self.askAboutPlan = askAboutPlan
        super.init()
        // An import, a reset or a preset changes the config from elsewhere; keep an open window truthful.
        NotificationCenter.default.addObserver(forName: ConfigStore.changed, object: nil, queue: .main) { [weak self] _ in
            if self?.window?.isVisible == true { self?.syncControls() }
        }
    }

    /// Opens the window, optionally with the field for one scope's budget ready to type in.
    func show(focusing scope: Scope? = nil) {
        if window == nil { build() }
        syncControls()
        bringToFront()
        window?.makeKeyAndOrderFront(nil)
        if let scope = scope, let field = budgetFields[scope] { window?.makeFirstResponder(field) }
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

        let askRow = NSStackView(views: [Self.button("Ask Claude about my plan", #selector(askAboutPlanClicked(_:)), self)])
        let askNote = Self.note("Opens Claude with your usage history and a prompt that works out budgets for your plan. "
                                + "When it answers with a JSON block, copy it and click Paste under Configuration.")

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

        presetsButton.addItem(withTitle: "Presets")
        for preset in Preset.all {
            presetsButton.addItem(withTitle: preset.name)
            presetsButton.lastItem?.toolTip = preset.summary
        }
        presetsButton.target = self
        presetsButton.action = #selector(presetChosen)
        let editRow = NSStackView(views: [Self.button("Edit menu bar…", #selector(editMenuBarClicked), self)])
        let moveRow = NSStackView(views: [presetsButton, Self.button("Import…", #selector(importConfig), self),
                                          Self.button("Export…", #selector(exportConfig), self)])
        let clipboardRow = NSStackView(views: [Self.button("Copy", #selector(copyConfig), self),
                                               Self.button("Paste", #selector(pasteConfig), self),
                                               Self.button("Reset…", #selector(resetConfig), self)])
        moveRow.spacing = 8
        clipboardRow.spacing = 8
        let configNote = Self.note("The menu bar elements and the settings above travel together as one JSON file. "
                                   + "Import, paste, presets and reset replace them and can't be undone.")

        let grid = NSGridView(views: budgetRows + [
            [NSGridCell.emptyContentView, budgetNote],
            [NSGridCell.emptyContentView, askRow],
            [NSGridCell.emptyContentView, askNote],
            [Self.label("Week starts on"), weekStartPopup],
            [Self.label("Refresh every"), refreshPopup],
            [Self.label("Menu bar"), editRow],
            [Self.label("Configuration"), moveRow],
            [NSGridCell.emptyContentView, clipboardRow],
            [NSGridCell.emptyContentView, configNote],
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

    private static func button(_ title: String, _ action: Selector, _ target: AnyObject) -> NSButton {
        NSButton(title: title, target: target, action: action)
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

    /// Shows what is stored. A budget field being typed in is left alone (an unrelated commit must not wipe the text)
    /// unless `overwritingEdits` says its text has just been judged.
    private func syncControls(overwritingEdits: Bool = false) {
        let settings = store.current.settings
        for scope in budgetScopes {
            guard let field = budgetFields[scope], overwritingEdits || field.currentEditor() == nil else { continue }
            field.stringValue = settings.budgets.amount(for: scope)
                .flatMap { numberFormatter.string(from: NSNumber(value: $0)) } ?? ""
        }
        weekStartPopup.selectItem(at: WeekStart.allCases.firstIndex(of: settings.weekStart) ?? 0)
        // An imported interval that is not one of the choices gets its own item, so the popup tells the truth.
        refreshPopup.removeAllItems()
        refreshPopup.addItems(withTitles: Settings.refreshChoices.map { $0.label })
        if let index = Settings.refreshChoices.firstIndex(where: { $0.seconds == settings.refreshSeconds }) {
            refreshPopup.selectItem(at: index)
        } else {
            refreshPopup.addItem(withTitle: Settings.refreshDescription(settings.refreshSeconds))
            refreshPopup.selectItem(at: Settings.refreshChoices.count)
        }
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
                syncControls(overwritingEdits: true)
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
        syncControls(overwritingEdits: true)
    }

    // MARK: Configuration actions

    @objc private func editMenuBarClicked() { editMenuBar() }
    @objc private func askAboutPlanClicked(_ sender: NSButton) { askAboutPlan(sender) }

    @objc private func importConfig() { actions.importFile(on: window) }
    @objc private func exportConfig() { actions.export(on: window) }
    @objc private func copyConfig() { actions.copy() }
    @objc private func pasteConfig() { actions.paste(on: window) }
    @objc private func resetConfig() { actions.reset(on: window) }

    @objc private func presetChosen() {
        // Found by name: item 0 of a pull-down is its title, not a preset.
        guard let preset = Preset.all.first(where: { $0.name == presetsButton.titleOfSelectedItem }) else { return }
        actions.apply(preset, on: window) { [weak self] applied in
            guard applied, let self = self,
                  let scope = preset.fieldToFocus(budgets: self.store.current.settings.budgets),
                  let field = self.budgetFields[scope] else { return }
            self.window?.makeFirstResponder(field)   // the budget this preset needs
        }
    }

    @objc private func weekStartChanged() {
        let index = weekStartPopup.indexOfSelectedItem
        if WeekStart.allCases.indices.contains(index) { change { $0.settings.weekStart = WeekStart.allCases[index] } }
    }

    @objc private func refreshChanged() {
        let index = refreshPopup.indexOfSelectedItem
        if Settings.refreshChoices.indices.contains(index) { change { $0.settings.refreshSeconds = Settings.refreshChoices[index].seconds } }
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
    }
}

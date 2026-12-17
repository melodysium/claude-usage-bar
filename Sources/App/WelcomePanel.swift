import AppKit

/// Shown on first launch (nothing stored yet): what the app does, the default, a few presets that need a budget, and
/// importing a configuration file. Choosing anything stores a configuration; closing the panel without choosing
/// stores the default, so it is shown only once.
final class WelcomePanelController: NSObject, NSWindowDelegate {
    private let store: ConfigStore
    private let actions: ConfigActions
    /// Opens Settings, with the field for one scope's budget focused when a preset needs it.
    private let openSettings: (Scope?) -> Void
    /// Starts "Ask Claude about my plan" from the given button; the closure runs just before the prompt is handed over.
    private let askAboutPlan: (NSButton, @escaping () -> Void) -> Void
    private var window: NSWindow?

    init(store: ConfigStore, actions: ConfigActions, askAboutPlan: @escaping (NSButton, @escaping () -> Void) -> Void,
         openSettings: @escaping (Scope?) -> Void) {
        self.store = store
        self.actions = actions
        self.askAboutPlan = askAboutPlan
        self.openSettings = openSettings
    }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Welcome to Claude Usage Bar"
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.contentView = makeContent()
            w.contentView?.layoutSubtreeIfNeeded()
            w.setContentSize(w.contentView?.fittingSize ?? .zero)
            w.center()
            window = w
        }
        bringToFront()
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: Layout

    /// The panel's content, separate from the window so it can be drawn without one.
    func makeContent() -> NSView {
        let width: CGFloat = 440

        func text(_ string: String, size: CGFloat = 12, bold: Bool = false, dim: Bool = false) -> NSTextField {
            let field = NSTextField(wrappingLabelWithString: string)
            field.font = bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size)
            field.textColor = dim ? .secondaryLabelColor : .labelColor
            field.preferredMaxLayoutWidth = width
            return field
        }

        var rows: [NSView] = [
            text("Welcome", size: 20, bold: true),
            text("The menu bar can show what Claude Code has cost you today, this week or this month, as text, pies, "
                 + "rings, bars or dots, colored against a budget you set. Pick a starting point; everything can be "
                 + "changed later in Settings."),
            choice(button: "Use the default", action: #selector(useDefault),
                   note: "Today's and this month's spend as plain text, like $3d $41m. Needs no budget."),
            text("Presets that use a budget (Settings opens so you can enter it)", bold: true),
        ]
        for (index, preset) in Preset.all.enumerated() {
            let b = NSButton(title: preset.name, target: self, action: #selector(usePreset(_:)))
            b.tag = index
            rows.append(choice(button: b, note: preset.summary))
        }
        rows.append(text("Not sure what budget to set?", bold: true))
        rows.append(choice(button: "Ask Claude about my plan", action: #selector(askAboutPlanClicked(_:)),
                           note: "Opens Claude with your usage history and a prompt that works out budgets for your plan. "
                               + "Paste its answer in Settings."))
        rows.append(text("Or bring a configuration you exported before:", bold: true))
        rows.append(choice(button: "Import a configuration file…", action: #selector(importFile),
                           note: "You can also paste one later from Settings."))

        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.setCustomSpacing(18, after: rows[1])
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
        ])
        return content
    }

    /// A button with its one-line explanation beside it.
    private func choice(button title: String, action: Selector, note: String) -> NSView {
        choice(button: NSButton(title: title, target: self, action: action), note: note)
    }

    private func choice(button: NSButton, note: String) -> NSView {
        button.widthAnchor.constraint(equalToConstant: 190).isActive = true
        let label = NSTextField(wrappingLabelWithString: note)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.preferredMaxLayoutWidth = 230
        let row = NSStackView(views: [button, label])
        row.spacing = 10
        row.alignment = .centerY
        return row
    }

    // MARK: Choices

    @objc private func useDefault() { finish(config: store.current, focusing: nil) }

    @objc private func usePreset(_ sender: NSButton) {
        guard Preset.all.indices.contains(sender.tag) else { return }
        let preset = Preset.all[sender.tag]
        let config = preset.applied(to: store.current)
        finish(config: config, focusing: preset.fieldToFocus(budgets: config.settings.budgets), opensSettings: true)
    }

    /// Uses the default elements, like closing the panel, and opens Settings (where the answer is pasted) just before
    /// Claude opens. If the user chose something else or closed the panel while the history was being read, that choice
    /// stands and only Claude opens.
    @objc private func askAboutPlanClicked(_ sender: NSButton) {
        askAboutPlan(sender) { [weak self] in
            guard let self = self, self.window?.isVisible == true else { return }
            self.finish(config: self.store.current, focusing: nil, opensSettings: true)
        }
    }

    @objc private func importFile() {
        actions.importFile(on: window) { [weak self] applied in
            if applied { self?.finish(config: nil, focusing: nil) }
        }
    }

    /// Stores the choice (nil when something else already did), closes the panel and, for a preset, opens Settings.
    private func finish(config: Config?, focusing scope: Scope?, opensSettings: Bool = false) {
        if let config = config { store.commit(config) }
        window?.close()
        if opensSettings { openSettings(scope) }
    }

    // MARK: Delegate

    func windowWillClose(_ notification: Notification) {
        if store.status == .absent { store.commit(store.current) }   // closed without choosing: the default
    }
}

import AppKit
import ServiceManagement

final class SettingsWindowController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    private var window: NSWindow?
    private let limitField = NSTextField()
    private let refreshPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let logsLabel = NSTextField(labelWithString: "")
    private let centsCheckbox = NSButton(checkboxWithTitle: "Show cents ($12.34 instead of $12)", target: nil, action: nil)
    private let loginCheckbox = NSButton(checkboxWithTitle: "Launch at login", target: nil, action: nil)
    private let numberFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = .current
        f.maximumFractionDigits = 2
        f.isLenient = true
        return f
    }()

    func show() {
        if window == nil { build() }
        syncControls()
        bringToFront()
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: Layout

    private func build() {
        limitField.alignment = .right
        limitField.delegate = self
        limitField.target = self
        limitField.action = #selector(commitLimit)
        limitField.widthAnchor.constraint(equalToConstant: 90).isActive = true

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

        centsCheckbox.target = self
        centsCheckbox.action = #selector(centsChanged)

        let limitNote = Self.note(
            "The pie fills as this month's estimated spend approaches this amount "
            + "(new installs start at $100). Find your own cap or plan usage at ",
            link: ("claude.ai/settings/usage", Settings.claudeUsageURL))
        let logsNote = Self.note("Where Claude Code stores its session logs. Reset uses the default location.")

        let grid = NSGridView(views: [
            [Self.label("Monthly cap (USD)"), limitField],
            [NSGridCell.emptyContentView, limitNote],
            [NSGridCell.emptyContentView, centsCheckbox],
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
        limitField.stringValue = numberFormatter.string(from: NSNumber(value: Settings.monthlyLimit)) ?? ""
        centsCheckbox.state = Settings.showCents ? .on : .off
        refreshPopup.selectItem(at: Settings.refreshChoices.firstIndex { $0.seconds == Settings.refreshSeconds } ?? 1)
        logsLabel.stringValue = Settings.logsFolder.path
        let login = SMAppService.mainApp.status
        loginCheckbox.state = (login == .enabled || login == .requiresApproval) ? .on : .off
    }

    @objc private func commitLimit() {
        let cleaned = limitField.stringValue.replacingOccurrences(of: "$", with: "").trimmingCharacters(in: .whitespaces)
        if let value = numberFormatter.number(from: cleaned)?.doubleValue,
           Settings.isValidLimit(value), value != Settings.monthlyLimit {
            Settings.monthlyLimit = value
        }
        syncControls()   // snaps invalid input back to the saved value
    }

    @objc private func centsChanged() {
        Settings.showCents = centsCheckbox.state == .on
    }

    @objc private func refreshChanged() {
        let index = refreshPopup.indexOfSelectedItem
        if index >= 0 { Settings.refreshSeconds = Settings.refreshChoices[index].seconds }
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

    func controlTextDidEndEditing(_ obj: Notification) { commitLimit() }

    func windowWillClose(_ notification: Notification) {
        window?.makeFirstResponder(nil)   // commits a half-typed cap
        // Closing the first-launch window accepts the suggested cap, so the app doesn't keep asking.
        if !Settings.isConfigured { Settings.monthlyLimit = Settings.monthlyLimit }
    }
}

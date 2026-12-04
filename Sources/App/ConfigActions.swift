import AppKit
import UniformTypeIdentifiers

/// The actions that replace the whole configuration: import, paste, presets and reset, plus export and copy. What is
/// read is judged by `ConfigCodec` and committed only through the store, after a confirmation that offers to export
/// the current configuration first (the app keeps no backup and has no undo). Dialogs and file panels are sheets on
/// the window given, or modal when there is none. Main thread only.
final class ConfigActions {
    private let store: ConfigStore

    init(store: ConfigStore) { self.store = store }

    // MARK: Export and copy

    /// Saves the current configuration as a JSON file. `done` is told whether a file was written (false when the
    /// panel is cancelled or the write fails), so a dialog that offered the export can come back either way.
    func export(on window: NSWindow?, done: ((Bool) -> Void)? = nil) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "claude-usage-bar-config.json"
        panel.message = "Export the menu bar configuration"
        run(panel, on: window) { [weak self] url in
            guard let self = self, let url = url else { done?(false); return }
            do {
                try ConfigCodec.emit(self.store.current).write(to: url, atomically: true, encoding: .utf8)
                done?(true)
            } catch {
                self.show(error: "Couldn't save the file", detail: error.localizedDescription, on: window)
                done?(false)
            }
        }
    }

    func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(ConfigCodec.emit(store.current), forType: .string)
    }

    // MARK: Import and paste

    /// Reads a JSON file and, if it is valid and the user confirms, replaces the configuration with it.
    func importFile(on window: NSWindow?, done: ((Bool) -> Void)? = nil) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.message = "Choose a configuration file to import"
        run(panel, on: window) { [weak self] url in
            guard let self = self, let url = url else { done?(false); return }
            let data: Data
            do { data = try Data(contentsOf: url) } catch {
                self.show(error: "Couldn't read the file", detail: error.localizedDescription, on: window)
                done?(false)
                return
            }
            self.review(title: "Import this configuration?",
                        body: "“\(url.lastPathComponent)” replaces your menu bar elements and settings. "
                            + "Anything the file leaves out stays as it is.",
                        makePlan: { [store = self.store] in store.plan(for: data) }, on: window, done: done)
        }
    }

    /// Reads JSON from the clipboard, through the same checks and confirmation as a file.
    func paste(on window: NSWindow?, done: ((Bool) -> Void)? = nil) {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            show(error: "Nothing to paste", detail: "The clipboard has no text. Copy a configuration first.", on: window)
            done?(false)
            return
        }
        let data = Data(text.utf8)
        review(title: "Paste this configuration?",
               body: "The clipboard's configuration replaces your menu bar elements and settings. "
                   + "Anything it leaves out stays as it is.",
               makePlan: { [store] in store.plan(for: data) }, on: window, done: done)
    }

    // MARK: Presets and reset

    /// Replaces the menu bar elements with a preset's, after the same confirmation. Budgets and other settings stay.
    func apply(_ preset: Preset, on window: NSWindow?, done: ((Bool) -> Void)? = nil) {
        review(title: "Use the “\(preset.name)” preset?",
               body: "It replaces your menu bar elements (\(preset.summary.lowercasedFirst)). Your budgets and other settings stay.",
               makePlan: { [store] in
                   ImportResult(base: store.current, config: preset.applied(to: store.current), problems: [], warnings: [])
               }, on: window, done: done)
    }

    /// Restores the default configuration, keeping the budgets as they are when the user confirms.
    func reset(on window: NSWindow?, done: ((Bool) -> Void)? = nil) {
        let alert = NSAlert()
        alert.messageText = "Reset to defaults?"
        alert.informativeText = "This restores the default menu bar elements and settings. Your budgets are kept. "
            + "There is no undo; export your current configuration first if you might want it back."
        alert.addButton(withTitle: "Reset")
        alert.addButton(withTitle: "Export current config first…")
        alert.addButton(withTitle: "Cancel")
        present(alert, on: window) { [weak self] response in
            guard let self = self else { return }
            switch response {
            case .alertFirstButtonReturn:
                self.store.commit(Config.reset(keepingBudgetsOf: self.store.current))
                done?(true)
            case .alertSecondButtonReturn:
                self.export(on: window) { _ in self.reset(on: window, done: done) }   // back to this dialog; never resets by itself
            default:
                done?(false)
            }
        }
    }

    // MARK: Confirming

    /// Judges the plan, then asks. A plan with problems is only shown, never applied. If the configuration changed
    /// while the dialog was open, the plan is made again and confirmed again.
    private func review(title: String, body: String, makePlan: @escaping () -> ImportResult,
                        on window: NSWindow?, done: ((Bool) -> Void)?) {
        let plan = makePlan()
        guard plan.isAccepted else {
            show(error: "This configuration can't be used", detail: Self.list(plan.problems, limit: 12), on: window)
            done?(false)
            return
        }
        let alert = NSAlert()
        alert.messageText = title
        var text = body + " There is no undo; export your current configuration first if you might want it back."
        if !plan.warnings.isEmpty { text += "\n\nNotes:\n" + Self.list(plan.warnings, limit: 8) }
        alert.informativeText = text
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Export current config first…")
        alert.addButton(withTitle: "Cancel")
        present(alert, on: window) { [weak self] response in
            guard let self = self else { return }
            switch response {
            case .alertFirstButtonReturn:
                switch self.store.apply(plan) {
                case .applied: done?(true)
                case .stale: self.review(title: title, body: body, makePlan: makePlan, on: window, done: done)
                case .rejected: done?(false)
                }
            case .alertSecondButtonReturn:
                self.export(on: window) { _ in
                    self.review(title: title, body: body, makePlan: makePlan, on: window, done: done)
                }
            default:
                done?(false)
            }
        }
    }

    private static func list(_ issues: [ImportIssue], limit: Int) -> String {
        let shown = issues.prefix(limit).map { "• \($0.path): \($0.message)" }
        let more = issues.count > limit ? ["…and \(issues.count - limit) more"] : []
        return (shown + more).joined(separator: "\n")
    }

    // MARK: Presenting

    private func present(_ alert: NSAlert, on window: NSWindow?, _ handler: @escaping (NSApplication.ModalResponse) -> Void) {
        if let window = window, window.isVisible {
            alert.beginSheetModal(for: window, completionHandler: handler)
        } else {
            bringToFront()
            handler(alert.runModal())
        }
    }

    private func show(error title: String, detail: String, on window: NSWindow?) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = detail
        present(alert, on: window) { _ in }
    }

    /// Runs a file panel as a sheet when there is a window, modally otherwise, and hands back the chosen URL.
    private func run(_ panel: NSSavePanel, on window: NSWindow?, _ handler: @escaping (URL?) -> Void) {
        if let window = window, window.isVisible {
            panel.beginSheetModal(for: window) { response in handler(response == .OK ? panel.url : nil) }
        } else {
            bringToFront()
            handler(panel.runModal() == .OK ? panel.url : nil)
        }
    }
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

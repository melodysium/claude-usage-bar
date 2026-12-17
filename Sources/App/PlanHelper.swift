import AppKit

/// "Ask Claude about my plan": reads the usage history, builds the prompt (`PlanPrompt`) and opens it in the Claude
/// desktop app. Nothing is sent from here: the app only fills the prompt in, and the user reads it and presses Enter.
/// Without the desktop app, the prompt goes on the clipboard and claude.ai opens, after asking. The answer comes back
/// the way any configuration does, through Settings → Paste. Main thread only.
final class PlanHelper {
    private let store: ConfigStore
    private let queue = DispatchQueue(label: "claude-usage-bar.plan", qos: .userInitiated)
    private var busy = false

    init(store: ConfigStore) { self.store = store }

    /// Reads the history (it can take a few seconds on a large logs folder), then hands the prompt over. `button` shows
    /// the wait. `beforeHandover` runs on the main thread just before the prompt is opened in Claude, so whatever it
    /// puts on screen is already there and Claude ends up in front. It does not run when the user cancels the fallback.
    func start(button: NSButton? = nil, beforeHandover: (() -> Void)? = nil) {
        guard !busy else { return }
        busy = true
        let title = button?.title
        button?.isEnabled = false
        button?.title = "Reading your usage…"
        let folder = Settings.logsFolder
        queue.async { [weak self] in
            let history = UsageScanner().history(logsFolder: folder)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.busy = false
                button?.isEnabled = true
                if let title = title { button?.title = title }
                self.open(history: history, beforeHandover: beforeHandover)
            }
        }
    }

    private func open(history: UsageHistory, beforeHandover: (() -> Void)?) {
        let prompt = PlanPrompt.make(history: history, settings: store.current.settings, now: Date(),
                                     calendar: Periods.calendar(timeZone: .autoupdatingCurrent))
        let link = PlanPrompt.link(for: prompt)
        if NSWorkspace.shared.urlForApplication(toOpen: link) != nil {
            beforeHandover?()
            if NSWorkspace.shared.open(link) { return }
            // The app was there but would not open the link: ask like when it is missing (Settings is already open).
            offerWeb(prompt, beforeHandover: nil)
            return
        }
        offerWeb(prompt, beforeHandover: beforeHandover)
    }

    private func offerWeb(_ prompt: String, beforeHandover: (() -> Void)?) {
        let alert = NSAlert()
        alert.messageText = "The Claude desktop app isn't available"
        alert.informativeText = "Claude Usage Bar can fill the prompt in only in the Claude desktop app. "
            + "It can copy the prompt and open claude.ai instead: start a new chat there, paste, and press Enter."
        alert.addButton(withTitle: "Copy prompt and open claude.ai")
        alert.addButton(withTitle: "Cancel")
        bringToFront()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        beforeHandover?()
        copyAndOpenWeb(prompt)
    }

    private func copyAndOpenWeb(_ prompt: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(prompt, forType: .string)
        NSWorkspace.shared.open(PlanPrompt.fallbackURL)
    }
}

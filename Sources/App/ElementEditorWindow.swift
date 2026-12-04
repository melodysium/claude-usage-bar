import AppKit
import SwiftUI

/// Opens the element editor: SwiftUI hosted in an AppKit window. Edits go to the store as they are made.
final class ElementEditorWindowController: NSObject, NSWindowDelegate {
    private let model: ElementEditorModel
    /// Opens Settings with a budget field ready to type in (the ⚠ row's link).
    private let openBudget: (Scope) -> Void
    private var window: NSWindow?

    init(store: ConfigStore, openBudget: @escaping (Scope) -> Void) {
        model = ElementEditorModel(store: store)
        self.openBudget = openBudget
        super.init()
    }

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: ElementEditorView(model: model, openBudget: openBudget))
            hosting.sizingOptions = [.preferredContentSize]   // the default clamps the window narrower than the form
            let w = NSWindow(contentViewController: hosting)
            w.styleMask = [.titled, .closable, .resizable]
            w.title = "Menu Bar Elements"
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        }
        bringToFront()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // An open color panel keeps the window alive and can be left dangling.
        NSColorPanel.shared.close()
        // After this event, so a text field that is still first responder is not torn down under its own callback.
        DispatchQueue.main.async { [weak self] in
            guard self?.window?.isVisible != true else { return }
            self?.window?.contentViewController = nil
            self?.window = nil   // the SwiftUI content is rebuilt on the next open, so nothing stays in memory
        }
    }
}

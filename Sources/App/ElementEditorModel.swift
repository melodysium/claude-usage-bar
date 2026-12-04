import AppKit
import SwiftUI

/// The editor's view of the menu bar: what the store holds, plus a row identity the views need (it is not in `Config`
/// or the JSON). Every edit goes straight into the store, so the menu bar item is the preview. The model keeps no
/// draft; it publishes what the store says after each commit. Main thread only.
final class ElementEditorModel: ObservableObject {
    struct Row: Identifiable {
        let id: UUID
        var element: Element
    }

    private let store: ConfigStore
    /// One per element, in order. Edits made here keep them in step; a change from elsewhere that changes the count
    /// (import, a preset, reset) gives the rows new identities.
    private var ids: [UUID] = []
    private var observer: NSObjectProtocol?

    @Published private(set) var rows: [Row] = []
    @Published private(set) var budgets = Budgets()
    @Published private(set) var canAdd = true
    /// The easter egg line shown in an element's form while its cents setting is `always`.
    @Published private var phrases: [UUID: String] = [:]

    /// The tiny face beside the easter egg line. A property so tests and drivers can supply one.
    var easterEggImage: NSImage? = Bundle.main.image(forResource: "huh")

    init(store: ConfigStore) {
        self.store = store
        reload()
        observer = NotificationCenter.default.addObserver(forName: ConfigStore.changed, object: nil, queue: .main) { [weak self] _ in
            self?.reload()
        }
    }

    deinit { if let observer = observer { NotificationCenter.default.removeObserver(observer) } }

    private func reload() {
        let config = store.current
        let elements = config.menuBar.elements
        if ids.count != elements.count { ids = elements.map { _ in UUID() } }
        rows = zip(ids, elements).map { Row(id: $0, element: $1) }
        budgets = config.settings.budgets
        canAdd = config.menuBar.canAdd
    }

    // MARK: Reading

    func index(of id: UUID) -> Int? { ids.firstIndex(of: id) }

    func canMoveUp(_ id: UUID) -> Bool { (index(of: id) ?? 0) > 0 }
    func canMoveDown(_ id: UUID) -> Bool { index(of: id).map { $0 < ids.count - 1 } ?? false }

    /// The budget field that would give this element a budget, or nil.
    func fieldToFix(_ element: Element) -> Scope? { budgets.fieldToFix(element) }

    func phrase(for id: UUID) -> String { phrases[id] ?? EasterEgg.phrases[0] }

    /// A binding to one property of one element. Edits write through to the store.
    func binding<Value>(_ id: UUID, _ keyPath: WritableKeyPath<Element, Value>, fallback: Value) -> Binding<Value> {
        Binding(
            get: { [weak self] in self?.element(id)?[keyPath: keyPath] ?? fallback },
            set: { [weak self] value in self?.update(id) { $0[keyPath: keyPath] = value } })
    }

    private func element(_ id: UUID) -> Element? { rows.first { $0.id == id }?.element }

    // MARK: Editing

    func update(_ id: UUID, _ change: (inout Element) -> Void) {
        guard let index = index(of: id) else { return }
        let before = element(id)?.centsBelow
        var config = store.current
        config.menuBar.update(at: index, change)
        // A new line of the easter egg each time the setting lands on "always".
        if before != .always, config.menuBar.elements[index].centsBelow == .always {
            phrases[id] = EasterEgg.next(after: phrases[id])
        }
        commit(config)
    }

    /// Appends a new element. Does nothing when the menu bar is full (the view says why it cannot).
    func add() {
        var config = store.current
        guard config.menuBar.add(Element(type: .usageText, scope: .day)) else { return }
        ids.append(UUID())
        commit(config)
    }

    func remove(_ id: UUID) {
        guard let index = index(of: id) else { return }
        var config = store.current
        guard config.menuBar.remove(at: index) else { return }
        ids.remove(at: index)
        phrases[id] = nil
        commit(config)
    }

    func duplicate(_ id: UUID) {
        guard let index = index(of: id) else { return }
        var config = store.current
        guard config.menuBar.duplicate(at: index) else { return }
        ids.insert(UUID(), at: index + 1)
        commit(config)
    }

    func moveUp(_ id: UUID) { move(id, by: -1) }
    func moveDown(_ id: UUID) { move(id, by: 1) }

    private func move(_ id: UUID, by offset: Int) {
        guard let index = index(of: id) else { return }
        var config = store.current
        guard config.menuBar.move(from: index, to: index + offset) else { return }
        ids.insert(ids.remove(at: index), at: index + offset)
        commit(config)
    }

    private func commit(_ config: Config) {
        if config != store.current { store.commit(config) }
        reload()   // a no-op edit re-syncs the views too, and the views never wait for the notification
    }
}

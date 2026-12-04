import Foundation

/// The ordered elements of the menu bar item, at most `maxElements`. The limit holds in every observable state: the
/// list is only reachable through these methods, and anything built from JSON uses them too.
struct MenuBar: Equatable {
    static let maxElements = 6

    private(set) var elements: [Element]

    /// No elements (the item then shows a fallback glyph).
    init() { elements = [] }

    /// `nil` when there are more than `maxElements`.
    init?(elements: [Element]) {
        guard elements.count <= Self.maxElements else { return nil }
        self.elements = elements
    }

    var canAdd: Bool { elements.count < Self.maxElements }

    /// Appends. Returns false, and changes nothing, when the menu bar is full.
    @discardableResult
    mutating func add(_ element: Element) -> Bool {
        guard canAdd else { return false }
        elements.append(element)
        return true
    }

    /// Returns false, and changes nothing, when `index` is out of range.
    @discardableResult
    mutating func remove(at index: Int) -> Bool {
        guard elements.indices.contains(index) else { return false }
        elements.remove(at: index)
        return true
    }

    /// Takes the element at `from` and puts it at index `to` of the resulting list.
    /// Returns false, and changes nothing, when either index is out of range.
    @discardableResult
    mutating func move(from: Int, to: Int) -> Bool {
        guard elements.indices.contains(from), elements.indices.contains(to) else { return false }
        elements.insert(elements.remove(at: from), at: to)
        return true
    }

    /// Inserts a copy right after the original. Returns false, and changes nothing, when full or out of range.
    @discardableResult
    mutating func duplicate(at index: Int) -> Bool {
        guard canAdd, elements.indices.contains(index) else { return false }
        elements.insert(elements[index], at: index + 1)
        return true
    }

    /// Edits one element in place. Returns false when `index` is out of range.
    @discardableResult
    mutating func update(at index: Int, _ change: (inout Element) -> Void) -> Bool {
        guard elements.indices.contains(index) else { return false }
        change(&elements[index])
        return true
    }
}

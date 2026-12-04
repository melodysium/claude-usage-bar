import Foundation

/// `#rrggbb`, stored in lowercase and nothing else (no alpha, no short form). Never round-tripped through a color type.
struct HexColor: Equatable {
    /// Always `#` followed by six lowercase hex digits.
    let text: String

    /// Accepts either case. Rejects `#abc`, forms with alpha and anything that is not exactly `#` plus six hex digits.
    init?(_ candidate: String) {
        let scalars = Array(candidate.unicodeScalars)
        guard scalars.count == 7, scalars[0] == "#" else { return nil }
        for scalar in scalars.dropFirst() {
            switch scalar {
            case "0"..."9", "a"..."f", "A"..."F": break
            default: return nil
            }
        }
        text = candidate.lowercased()
    }

    /// Each channel, 0...255.
    var red: Int { channel(1) }
    var green: Int { channel(3) }
    var blue: Int { channel(5) }

    private func channel(_ offset: Int) -> Int {
        let start = text.index(text.startIndex, offsetBy: offset)
        return Int(text[start..<text.index(start, offsetBy: 2)], radix: 16) ?? 0
    }
}

enum ElementColor: Equatable {
    /// The blue, orange, red curve for spend against pace. Falls back to the menu bar's color without a budget.
    case standard
    /// The menu bar's own label color.
    case fixedAuto
    case fixedHex(HexColor)
}

enum LabelColor: String, CaseIterable {
    /// The menu bar's own color.
    case menuBarColor = "none"
    /// The element's color.
    case element
}

/// Text drawn before or after an element. Whitespace is significant and never trimmed.
struct ElementLabel: Equatable {
    var text: String
    var color: LabelColor

    static let empty = ElementLabel(text: "", color: .menuBarColor)
}

/// When a text amount shows cents (`$12.34`) rather than whole dollars (`$12`).
enum CentsSetting: Equatable {
    case never
    /// Cents below this dollar amount. Canonical values are finite and above 0.
    case below(Double)
    case always

    static let `default` = CentsSetting.below(100)

    /// The same setting in its one canonical form: `.below(0)` is `.never`, `.below(.infinity)` is `.always`, and a
    /// NaN or negative threshold becomes the default.
    var canonical: CentsSetting {
        switch self {
        case .never, .always: return self
        case .below(let amount):
            if amount.isNaN || amount < 0 { return .default }
            if amount == 0 { return .never }
            if amount == .infinity { return .always }
            return self
        }
    }

    /// The threshold for `Format.dollars(_:centsBelow:)`: 0 for never, infinity for always.
    var threshold: Double {
        switch canonical {
        case .never: return 0
        case .below(let amount): return amount
        case .always: return .infinity
        }
    }
}

enum Marker: String, CaseIterable {
    /// A thin line where today's share of the fill begins.
    case today
    case off = "none"
}

/// One thing drawn in the menu bar item.
///
/// An element never holds a property that does not apply to its type and scope (see `ElementType.traits`): such a
/// property is `nil`, and an applicable one is never `nil`. Every initializer and every mutation re-normalizes, so
/// changing the type or scope drops what stops applying and does not bring it back when changed back.
struct Element: Equatable {
    var type: ElementType { didSet { normalize() } }
    var scope: Scope { didSet { normalize() } }
    var color: ElementColor { didSet { normalize() } }
    var labelPrefix: ElementLabel { didSet { normalize() } }
    var labelSuffix: ElementLabel { didSet { normalize() } }
    /// `nil` exactly when `centsBelow` does not apply. Assigning `nil` to an applicable one restores the default.
    var centsBelow: CentsSetting? { didSet { normalize() } }
    /// `nil` exactly when `marker` does not apply. Assigning `nil` to an applicable one restores the default.
    var marker: Marker? { didSet { normalize() } }

    /// Properties that do not apply are dropped; applicable ones given as `nil` take their documented default.
    init(type: ElementType, scope: Scope, color: ElementColor = .standard, labelPrefix: ElementLabel = .empty,
         labelSuffix: ElementLabel = .empty, centsBelow: CentsSetting? = nil, marker: Marker? = nil) {
        self.type = type
        self.scope = scope
        self.color = color
        self.labelPrefix = labelPrefix
        self.labelSuffix = labelSuffix
        self.centsBelow = centsBelow
        self.marker = marker
        normalize()
    }

    /// Idempotent, and only writes when something changes, so the `didSet`s settle after one more pass.
    private mutating func normalize() {
        let cents: CentsSetting? = type.applies(.centsBelow, scope: scope) ? (centsBelow?.canonical ?? .default) : nil
        if centsBelow != cents { centsBelow = cents }
        let mark: Marker? = type.applies(.marker, scope: scope) ? (marker ?? .off) : nil
        if marker != mark { marker = mark }
    }

    /// Whether `property` applies to this element, per its type's traits.
    func applies(_ property: ElementProperty) -> Bool { type.applies(property, scope: scope) }

    /// Whether this element needs a budget for its scope, given its color.
    var needsBudget: Bool { type.traits.needsBudget(color: color) }
}

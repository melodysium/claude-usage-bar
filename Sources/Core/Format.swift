import Foundation

enum Format {
    /// "$12.34" below `centsBelow`, whole dollars ("$123") at or above it. 0 never shows cents, ∞ always does.
    /// The cutoff is judged on the amount as it would be displayed, so $99.996 reads "$100", not "$100.00".
    static func dollars(_ value: Double, centsBelow: Double = Settings.centsBelow) -> String {
        let showCents = (value * 100).rounded() / 100 < centsBelow
        return String(format: showCents ? "$%.2f" : "$%.0f", value)
    }

    /// How a "show cents below" choice reads next to the slider.
    static func centsThreshold(_ centsBelow: Double) -> String {
        if centsBelow == 0 { return "$0 (never)" }
        if centsBelow == .infinity { return "∞ (always)" }
        return "$" + String(format: "%.0f", centsBelow)
    }
}

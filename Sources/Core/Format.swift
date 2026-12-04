import Foundation

enum Format {
    /// The History window always uses this "show cents below" rule, whatever the menu bar elements are set to.
    static let historyCents = 100.0

    /// "$12.34" below `centsBelow`, whole dollars ("$123") at or above it. 0 never shows cents, ∞ always does.
    /// The cutoff is judged on the amount as it would be displayed, so $99.996 reads "$100", not "$100.00", and on
    /// its size, so a negative amount reads "-$3" and never "$-3". Nothing here reads a setting: the caller says.
    static func dollars(_ value: Double, centsBelow: Double) -> String {
        let showCents = abs((value * 100).rounded() / 100) < centsBelow
        let digits = String(format: showCents ? "$%.2f" : "$%.0f", abs(value))
        // The sign follows what is printed, so an amount that prints as zero (-0.4, or -0.5 rounding to "0") has none.
        return value < 0 && digits.contains(where: { "123456789".contains($0) }) ? "-" + digits : digits
    }

    /// How a "show cents below" choice reads next to the slider.
    static func centsThreshold(_ centsBelow: Double) -> String {
        if centsBelow == 0 { return "$0 (never)" }
        if centsBelow == .infinity { return "∞ (always)" }
        return "$" + String(format: "%.0f", centsBelow)
    }
}

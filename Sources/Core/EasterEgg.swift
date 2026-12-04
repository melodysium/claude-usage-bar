import Foundation

/// Lines shown beside the tiny face in Settings when "show cents below" is ∞. Each stays on one line
/// (see `maxLength`) so the window never changes width.
enum EasterEgg {
    static let maxLength = 40

    static let phrases = [
        "why are you like this?",
        "your menu bar isn't crowded enough?",
        "burning money, now to the penny",
        "$12.34 isn't precise enough for you?",
        "counting pennies on a four-figure bill",
        "no rounding. no mercy. no peace.",
        "every cent accounted for. every. cent.",
        "precision is a lifestyle, apparently",
        "somewhere, a rounding error weeps",
        "the cents are doing their best",
        "tracking pennies while the dollars burn",
        "oh, you REALLY like decimals",
        "rounding is free, you know",
    ]

    /// A phrase other than `current`, so landing on ∞ twice in a row doesn't repeat itself.
    static func next(after current: String?, using generator: inout some RandomNumberGenerator) -> String {
        let choices = phrases.filter { $0 != current }
        return choices.randomElement(using: &generator) ?? phrases[0]
    }

    static func next(after current: String?) -> String {
        var generator = SystemRandomNumberGenerator()
        return next(after: current, using: &generator)
    }
}

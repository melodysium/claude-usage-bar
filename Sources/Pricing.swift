import Foundation

/// List prices in USD per million tokens.
struct ModelPrice {
    let input: Double
    let output: Double
    let cacheRead: Double
}

enum Pricing {
    /// When the table below was last checked against Anthropic's published prices.
    static let lastReviewed = "2026-11-03"

    /// Cache writes are billed as a multiple of the input price.
    static let cacheWrite5mMultiplier = 1.25
    static let cacheWrite1hMultiplier = 2.0

    static let table: [String: ModelPrice] = [
        "claude-fable-5-2": ModelPrice(input: 8, output: 40, cacheRead: 0.2),
        "claude-fable-5-1": ModelPrice(input: 10, output: 50, cacheRead: 0.25),
        "claude-fable-5": ModelPrice(input: 10, output: 50, cacheRead: 0.25),
        "claude-opus-5-5": ModelPrice(input: 4, output: 20, cacheRead: 0.2),
        "claude-opus-5": ModelPrice(input: 5, output: 25, cacheRead: 0.5),
        "claude-opus-4-8": ModelPrice(input: 5, output: 25, cacheRead: 0.5),
        "claude-opus-4-7": ModelPrice(input: 5, output: 25, cacheRead: 0.5),
        "claude-opus-4-6": ModelPrice(input: 5, output: 25, cacheRead: 0.5),
        "claude-sonnet-5-5": ModelPrice(input: 2, output: 10, cacheRead: 0.1),
        "claude-sonnet-5": ModelPrice(input: 2, output: 10, cacheRead: 0.2),
        "claude-sonnet-4-6": ModelPrice(input: 3, output: 15, cacheRead: 0.3),
        "claude-haiku-5-5": ModelPrice(input: 0.1, output: 0.5, cacheRead: 0.01),
        "claude-haiku-4-5": ModelPrice(input: 1, output: 5, cacheRead: 0.1),
    ]

    private static let idsLongestFirst = table.keys.sorted { $0.count > $1.count }

    /// Looks up a model id, tolerating date suffixes such as `claude-haiku-4-5-20251001`.
    static func price(for model: String) -> ModelPrice? {
        if let exact = table[model] { return exact }
        return idsLongestFirst.first { model.hasPrefix($0) }.flatMap { table[$0] }
    }
}

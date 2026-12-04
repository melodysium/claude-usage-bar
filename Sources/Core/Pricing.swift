import Foundation

/// Prices in USD per million tokens, from https://platform.claude.com/docs/en/about-claude/pricing
struct ModelPrice {
    let input: Double
    let output: Double
    let cacheRead: Double
    /// Set when the model has a fast mode: requests with `speed: "fast"` cost this multiple.
    var fastMultiplier: Double? = nil
    /// A different price list for long prompts (Haiku 5.5 above 100K prompt tokens).
    var longPrompt: LongPromptTier? = nil
}

struct LongPromptTier {
    let threshold: Double
    let input: Double
    let output: Double
    let cacheRead: Double
}

enum Pricing {
    /// When the table below was last checked against the published prices.
    static let lastReviewed = "2026-11-11"

    /// Cache writes are billed as a multiple of the input price.
    static let cacheWrite5mMultiplier = 1.25
    static let cacheWrite1hMultiplier = 2.0
    /// Requests with `inference_geo: "us"` cost 1.1x on every token category.
    static let usOnlyInferenceMultiplier = 1.1

    /// Cache-read prices are set per model on the pricing page, not a fixed fraction of the input price
    /// (for example Fable 5 is 0.1x, Fable 5.1 and 5.2 are 0.025x, Sonnet 5.5 is 0.05x): copy them row by row.
    static let table: [String: ModelPrice] = {
        let fable52 = ModelPrice(input: 8, output: 40, cacheRead: 0.2, fastMultiplier: 2)
        let fable51 = ModelPrice(input: 10, output: 50, cacheRead: 0.25)
        let fable5 = ModelPrice(input: 10, output: 50, cacheRead: 1)
        let opusFast = ModelPrice(input: 5, output: 25, cacheRead: 0.5, fastMultiplier: 2)
        let opus = ModelPrice(input: 5, output: 25, cacheRead: 0.5)
        let opusOld = ModelPrice(input: 15, output: 75, cacheRead: 1.5)
        let sonnet4 = ModelPrice(input: 3, output: 15, cacheRead: 0.3)
        return [
            "claude-fable-5-2": fable52, "claude-mythos-5-2": fable52,
            "claude-fable-5-1": fable51, "claude-mythos-5-1": fable51,
            "claude-fable-5": fable5, "claude-mythos-5": fable5,
            "claude-opus-5-5": ModelPrice(input: 4, output: 20, cacheRead: 0.2, fastMultiplier: 2),
            "claude-opus-5": opusFast, "claude-opus-4-8": opusFast,
            "claude-opus-4-7": opus, "claude-opus-4-6": opus, "claude-opus-4-5": opus,
            "claude-opus-4-1": opusOld, "claude-opus-4": opusOld,
            "claude-sonnet-5-5": ModelPrice(input: 2, output: 10, cacheRead: 0.1),
            "claude-sonnet-5": ModelPrice(input: 2, output: 10, cacheRead: 0.2),
            "claude-sonnet-4-6": sonnet4, "claude-sonnet-4-5": sonnet4, "claude-sonnet-4": sonnet4,
            "claude-haiku-5-5": ModelPrice(input: 0.1, output: 0.5, cacheRead: 0.01,
                                           longPrompt: LongPromptTier(threshold: 100_000, input: 0.5, output: 2.5, cacheRead: 0.05)),
            "claude-haiku-4-5": ModelPrice(input: 1, output: 5, cacheRead: 0.1),
        ]
    }()

    /// Exact id, or the id with a `-YYYYMMDD` snapshot suffix. Anything else is "unpriced" on purpose,
    /// so a newer model is flagged instead of silently priced like an older one.
    static func price(for model: String) -> ModelPrice? {
        if let exact = table[model] { return exact }
        if let range = model.range(of: #"-\d{8}$"#, options: .regularExpression) {
            return table[String(model[..<range.lowerBound])]
        }
        return nil
    }
}

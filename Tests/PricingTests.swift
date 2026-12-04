import Foundation

func testPricing() {
    check(Pricing.price(for: "claude-sonnet-5-5")?.input == 2, "exact id")
    check(Pricing.price(for: "claude-haiku-4-5-20251001")?.input == 1, "date-suffixed id")
    check(Pricing.price(for: "claude-opus-4-1-20250805")?.output == 75, "date-suffixed id with dashes in the base")
    check(Pricing.price(for: "claude-opus-5-6") == nil, "an unknown newer model must stay unpriced, not match opus-5")
    check(Pricing.price(for: "gpt-5") == nil, "foreign model")
}

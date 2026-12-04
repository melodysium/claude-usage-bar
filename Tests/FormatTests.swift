import Foundation

func testFormat() {
    // Dollar formatting: "show cents below".
    check(Format.dollars(12.34, centsBelow: 100) == "$12.34", "under the cutoff shows cents")
    check(Format.dollars(123.45, centsBelow: 100) == "$123", "over the cutoff rounds to dollars")
    check(Format.dollars(100, centsBelow: 100) == "$100", "the cutoff itself is whole dollars (the old behavior)")
    check(Format.dollars(99.996, centsBelow: 100) == "$100", "rounds up across the cutoff instead of showing $100.00")
    check(Format.dollars(0.4, centsBelow: 0) == "$0" && Format.dollars(12.34, centsBelow: 0) == "$12", "0 never shows cents")
    check(Format.dollars(123456.78, centsBelow: .infinity) == "$123456.78", "infinity always shows cents")
    check(Format.dollars(999.99, centsBelow: 1000) == "$999.99" && Format.dollars(1000, centsBelow: 1000) == "$1000", "1000 cutoff")
    check(Format.dollars(-3, centsBelow: 0) == "-$3" && Format.dollars(-3, centsBelow: 100) == "-$3.00", "a negative amount puts the sign before the $")
    check(Format.dollars(-250, centsBelow: 100) == "-$250" && Format.dollars(-99.996, centsBelow: 100) == "-$100",
          "the cutoff compares the size of a negative amount")
    check(Format.dollars(-0.4, centsBelow: 0) == "$0" && Format.dollars(-0.004, centsBelow: 100) == "$0.00", "nothing rounds to a minus zero")
    check(Format.dollars(-0.5, centsBelow: 0) == "$0" && Format.dollars(-2.5, centsBelow: 0) == "-$2" && Format.dollars(-1.5, centsBelow: 0) == "-$2",
          "the sign follows the printed digits, so a half that prints as 0 has none")
    check(Format.historyCents == 100, "History keeps the original $100 rule")
    check(Settings.centsBelowChoices == [0, 1, 10, 100, 1000, .infinity], "choices: 0, powers of ten to 1000, infinity")
    check(Settings.centsBelowChoices[Settings.defaultCentsBelowIndex] == 100, "default is the original $100 behavior")
    check(Format.centsThreshold(0) == "$0 (never)" && Format.centsThreshold(.infinity) == "∞ (always)"
          && Format.centsThreshold(100) == "$100", "slider labels")
}

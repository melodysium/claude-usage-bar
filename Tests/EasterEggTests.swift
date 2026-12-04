import Foundation

func testEasterEgg() {
    // Easter egg phrases stay on one line, are distinct, and don't repeat back to back.
    check(EasterEgg.phrases.allSatisfy { !$0.isEmpty && $0.count <= EasterEgg.maxLength && !$0.contains("\n") },
          "phrases fit on one line: \(EasterEgg.phrases.filter { $0.count > EasterEgg.maxLength })")
    check(Set(EasterEgg.phrases).count == EasterEgg.phrases.count, "phrases are unique")
    check(EasterEgg.phrases[0] == "why are you like this?", "the original line is first")
    check((0..<200).allSatisfy { _ in EasterEgg.next(after: EasterEgg.phrases[0]) != EasterEgg.phrases[0] }, "never repeats the current phrase")
}

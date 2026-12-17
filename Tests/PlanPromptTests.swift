import Foundation

func testPlanPrompt() {
    func jsonBlock(in prompt: String) -> String? {
        guard let open = prompt.range(of: "```json\n"), let close = prompt.range(of: "\n```", range: open.upperBound..<prompt.endIndex) else { return nil }
        return String(prompt[open.upperBound..<close.lowerBound])
    }

    var history = UsageHistory()
    history.updated = nowPoint
    history.daily[day(jan15)] = 10
    history.daily[day(jan20)] = 5.25
    history.daily[day(feb3)] = 2
    var settings = PortableSettings(budgets: Budgets(monthly: 100), weekStart: .monday, refreshSeconds: 300)
    let prompt = PlanPrompt.make(history: history, settings: settings, now: nowPoint, calendar: cal)

    // What Claude is told about the data.
    check(prompt.contains("2020-01 $15.25") && prompt.contains("2020-02 (so far) $2.00"),
          "the prompt lists each month's total and marks the one in progress")
    check(prompt.contains("2020-01-15 $10.00") && prompt.contains("2020-01-20 $5.25") && prompt.contains("2020-02-03 $2.00"),
          "the prompt lists the days with usage")
    check(!prompt.contains("2020-01-16") && prompt.contains("Days not listed had no usage"), "days without usage are left out, and the prompt says so")
    check(prompt.contains("today is 2020-02-03"), "the prompt says what day it is, in the calendar's zone")
    check(prompt.contains("monthly $100.00, weekly not set, daily not set"), "the prompt states the current budgets")
    check(prompt.contains("not the subscription price") && prompt.contains("5-hour window") && prompt.contains("do not ask me to confirm"),
          "the prompt carries the meaning of the numbers, the 5-hour window and when to skip confirming")
    check(prompt.contains("in the same reply") && prompt.contains("complete JSON") && prompt.contains("softest")
          && prompt.contains("paste the JSON as it is") && prompt.contains("unknown or ambiguous"),
          "the prompt asks for the JSON in the first reply, names the softest numbers and waits only when the plan is unclear")
    check(!prompt.contains("wait for me to confirm or adjust it before you give the final answer"),
          "the prompt no longer waits for a confirmation before giving the JSON")
    check(prompt.contains("keep its current value") && !prompt.contains("Use null for any budget"),
          "the prompt tells Claude to keep a budget it cannot estimate, not to answer null (which would clear it)")

    // What the answer must look like: a configuration the Paste action accepts without touching anything but budgets.
    let block = jsonBlock(in: prompt)
    check(block != nil, "the prompt ends with one JSON block for the answer")
    let current = Config.default
    let template = ConfigCodec.parse(block ?? "", current: current)
    check(template.isAccepted && template.warnings.isEmpty, "the JSON template is accepted by the importer, without warnings")
    check(template.config?.menuBar == current.menuBar, "the template leaves the menu bar elements alone")
    check(template.config?.settings == settings, "the template holds the current budgets, week start and refresh interval")
    let answered = (block ?? "").replacingOccurrences(of: "\"monthly\": 100", with: "\"monthly\": 250.5")
        .replacingOccurrences(of: "\"daily\": null", with: "\"daily\": 8.25")
    let applied = ConfigCodec.parse(answered, current: current)
    check(applied.config?.settings.budgets == Budgets(monthly: 250.5, weekly: nil, daily: 8.25)
          && applied.config?.settings.weekStart == .monday && applied.config?.settings.refreshSeconds == 300,
          "an answer that changes only the budget numbers is applied that way, keeping week start and refresh")

    // Nothing to show yet.
    for missing in [nil, UsageHistory(), { () -> UsageHistory in var h = UsageHistory(); h.logsFolderFound = false; return h }()] {
        let none = PlanPrompt.make(history: missing, settings: settings, now: nowPoint, calendar: cal)
        check(none.contains("No Claude Code usage was found") && !none.contains("Months:") && jsonBlock(in: none) != nil,
              "with no history the prompt says so and still has the answer format")
    }
    settings.budgets = Budgets()
    check(PlanPrompt.make(history: history, settings: settings, now: nowPoint, calendar: cal)
            .contains("monthly not set, weekly not set, daily not set"), "unset budgets read as not set")

    // The prompt stays bounded, however much history there is.
    var big = UsageHistory()
    big.updated = nowPoint
    for back in 0..<800 { big.daily[cal.date(byAdding: .day, value: -back, to: day(feb3))!] = 999_999_999.99 }
    let largest = PlanPrompt.make(history: big, settings: PortableSettings(budgets: Budgets(monthly: 999_999_999.99, weekly: 999_999_999.99, daily: 999_999_999.99)),
                                  now: nowPoint, calendar: cal)
    check(largest.count < PlanPrompt.maxCharacters, "the longest prompt (12 months, 30 busy days, huge amounts) fits the link limit")
    let monthsLine = largest.components(separatedBy: "\n").first { $0.hasPrefix("Months:") } ?? ""
    let daysLine = largest.components(separatedBy: "\n").first { $0.hasPrefix("Last 30 days") } ?? ""
    func entries(_ line: String, _ pattern: String) -> Int { line.components(separatedBy: .init(charactersIn: ",")).filter { $0.range(of: pattern, options: .regularExpression) != nil }.count }
    check(entries(monthsLine, "20[0-9][0-9]-[0-9][0-9] ") == HistoryPoints.monthlyMaxCount, "exactly 12 months are listed, however long the history")
    check(entries(daysLine, "20[0-9][0-9]-[0-9][0-9]-[0-9][0-9] ") == HistoryPoints.dailyCount, "exactly the last 30 days are listed when each had usage")
    check(entries(monthsLine, "20[0-9][0-9]-[0-9][0-9] ") <= HistoryPoints.monthlyMaxCount
          && entries(daysLine, "20[0-9][0-9]-[0-9][0-9]-[0-9][0-9] ") <= HistoryPoints.dailyCount,
          "no more than 12 months and 30 days are listed")

    // The common defaults round-trip too (System default week start, one minute).
    let plain = PlanPrompt.make(history: history, settings: PortableSettings(), now: nowPoint, calendar: cal)
    check(ConfigCodec.parse(jsonBlock(in: plain) ?? "", current: current).config?.settings == PortableSettings(),
          "the template for the default week start and refresh interval is accepted and unchanged")

    // The link round-trips the prompt.
    let url = PlanPrompt.link(for: prompt)
    let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
    check(parts?.scheme == "claude" && parts?.host == "claude.ai" && parts?.path == "/new", "the link opens a new chat in the desktop app")
    check(parts?.queryItems?.count == 1 && parts?.queryItems?.first?.name == "q" && parts?.queryItems?.first?.value == prompt,
          "the link's q parameter decodes to exactly the prompt")
    let query = url.absoluteString.components(separatedBy: "?q=").last ?? ""
    check(!query.contains(" ") && !query.contains("+") && !query.contains("&") && !query.contains("#") && !query.contains("\n"),
          "the encoded prompt has no characters a link would misread")
    let odd = "a & b + c = d # e? 100% é ·"
    check(URLComponents(url: PlanPrompt.link(for: odd), resolvingAgainstBaseURL: false)?.queryItems?.first?.value == odd,
          "reserved characters and non-ASCII text survive the round trip")
}

import Foundation

/// The prompt behind "Ask Claude about my plan", and the link that opens it in the Claude desktop app. Pure: the
/// history, settings, date and calendar come in as arguments, so the same inputs always give the same text.
///
/// The prompt asks Claude to work out budgets for the user's plan and to end with a budgets-only configuration that the
/// user pastes into Settings (the existing Paste action checks it and asks before saving). The configuration carries the
/// current week start and refresh interval because a present `settings` group takes their defaults when they are left out.
enum PlanPrompt {
    /// The Claude desktop app cuts a link's prompt at roughly 14,000 characters; staying well under keeps the end,
    /// which holds the answer format, from being lost.
    static let maxCharacters = 12_000

    /// Where to send the user when the desktop app is not there to open the link: a chat they paste the prompt into.
    static let fallbackURL = URL(string: "https://claude.ai/new")!

    // MARK: The link

    /// `claude://claude.ai/new?q=…` opens a new chat in the desktop app with the prompt filled in, not sent.
    static func link(for prompt: String) -> URL {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let encoded = prompt.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
        return URL(string: "claude://claude.ai/new?q=" + encoded)!
    }

    // MARK: The prompt

    /// `history` is nil when it could not be read (no logs folder, or the scan has not run).
    static func make(history: UsageHistory?, settings: PortableSettings, now: Date, calendar: Calendar) -> String {
        let budgets = settings.budgets
        let template = """
        {
          "version": 1,
          "settings": {
            "budget": { "monthly": \(budget(budgets.monthly)), "weekly": \(budget(budgets.weekly)), "daily": \(budget(budgets.daily)) },
            "weekStart": "\(settings.weekStart.rawValue)",
            "refreshSeconds": \(ConfigCodec.number(settings.refreshSeconds))
          }
        }
        """
        let text = """
        I use a small macOS menu bar app, Claude Usage Bar, that shows my estimated Claude Code spend against budgets in US \
        dollars: a monthly, a weekly and a daily budget, each optional. Help me choose budgets that suit my plan.

        What the numbers are: the app prices my local Claude Code logs at Anthropic's public API list prices. They are \
        "API-equivalent dollars", not what I pay, and not the subscription price. Subscription plans do not publish their \
        usage limits in dollars, so I need your best informed estimate of what my plan's allowance is worth in these same \
        dollars, or the exact dollar limit if my account has one.

        Please do this:
        1. Ask me which plan or account I use (for example Pro, Max, Team, Enterprise, a work account with a monthly spend \
        limit, or API billing), unless this conversation already says.
        2. Search the web for the current official limits of that plan (Anthropic's support and pricing pages) and tell me \
        what you found, with links. Plans describe usage as a multiple of Pro usage in a 5-hour window and a weekly limit, \
        and they change, so do not rely on memory.
        3. Use my history below to judge how my usage relates to those limits, for example whether my busiest weeks \
        plausibly reached a weekly limit and how much headroom my typical days leave. Say which numbers you relied on.
        4. If my account has a clear monthly dollar limit (a work account with a spend cap, an API budget), use it as the \
        monthly budget and do not ask me to confirm. Otherwise, once you know my plan and have researched its limits, do \
        not wait for my confirmation: in the same reply, give your estimate with a few lines of reasoning and the \
        complete JSON described below. Say that the numbers are best-effort estimates, name the one or two that are the \
        softest, and tell me I can paste the JSON as it is, edit a value in the app afterwards, or ask you to adjust it. \
        Wait for my answer before giving numbers only when something blocks a reasonable estimate, mainly when my plan is \
        unknown or ambiguous.
        5. For the weekly and daily budgets: if the plan has a weekly limit, estimate that. Otherwise derive them from the \
        monthly figure (about 7/30 of it for a week and 1/30 for a day, adjusted if my usage is lumpy). The app only has \
        day, week and month budgets, so a 5-hour window cannot be saved: explain in a sentence how it relates and move on.
        6. If you cannot estimate a budget reasonably, keep its current value from the JSON below. Pasting null clears a \
        budget that is set, so use null only if I ask you to clear one.

        Give exactly one JSON code block per reply, in the shape below (in the same reply as your estimate, see step 4), and tell me \
        to copy it, open Claude Usage Bar's \
        Settings and click Paste (the app checks that it is valid and asks me to confirm before replacing my settings). \
        Change only the budget values you decided on, to plain numbers in US dollars (0.01 to 1000000000), keep every \
        other value exactly as it is and add no other keys. The values shown are my current settings (null means not set).

        ```json
        \(template)
        ```

        My usage (estimated API-equivalent dollars from my local Claude Code logs; today is \(day(now, calendar))):
        \(historySection(history, now: now, calendar: calendar))

        My current budgets in the app: monthly \(display(budgets.monthly)), weekly \(display(budgets.weekly)), \
        daily \(display(budgets.daily)).
        """
        return text
    }

    // MARK: History

    private static func historySection(_ history: UsageHistory?, now: Date, calendar: Calendar) -> String {
        guard let history = history, history.logsFolderFound, !history.daily.isEmpty else {
            return "No Claude Code usage was found in my logs yet, so there is no history to go on."
        }
        let currentMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now))!
        let months = HistoryPoints.monthly(history, now: now, calendar: calendar).map { point -> String in
            let name = month(point.start, calendar)
            return "\(name)\(point.start == currentMonth ? " (so far)" : "") \(money(point.cost))"
        }
        let days = HistoryPoints.daily(history, now: now, calendar: calendar)
        let busy = days.filter { $0.cost > 0 }.map { "\(day($0.start, calendar)) \(money($0.cost))" }
        return """
        Months: \(months.joined(separator: ", ")).
        Last \(HistoryPoints.dailyCount) days, with usage: \(busy.isEmpty ? "none" : busy.joined(separator: ", ")). Days not listed had no usage.
        """
    }

    // MARK: Formatting

    private static func money(_ amount: Double) -> String { Format.dollars(amount, centsBelow: .infinity) }
    private static func display(_ amount: Double?) -> String { amount.map(money) ?? "not set" }
    private static func budget(_ amount: Double?) -> String { amount.map(ConfigCodec.number) ?? "null" }

    private static func day(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private static func month(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }
}

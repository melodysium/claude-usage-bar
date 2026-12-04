import Foundation

/// Optional USD amounts per scope. An amount that fails `Settings.isValidLimit` is never held: assigning one is ignored
/// (as `Settings.monthlyLimit` does), and building from one leaves that budget unset.
struct Budgets: Equatable {
    var monthly: Double? { didSet { if !Budgets.isValid(monthly) { monthly = oldValue } } }
    var weekly: Double? { didSet { if !Budgets.isValid(weekly) { weekly = oldValue } } }
    var daily: Double? { didSet { if !Budgets.isValid(daily) { daily = oldValue } } }

    init(monthly: Double? = nil, weekly: Double? = nil, daily: Double? = nil) {
        self.monthly = Budgets.isValid(monthly) ? monthly : nil
        self.weekly = Budgets.isValid(weekly) ? weekly : nil
        self.daily = Budgets.isValid(daily) ? daily : nil
    }

    static func isValid(_ amount: Double?) -> Bool {
        guard let amount else { return true }
        return Settings.isValidLimit(amount)
    }

    /// The budget set for exactly this scope (resolution to a higher scope is not done here).
    func amount(for scope: Scope) -> Double? {
        switch scope {
        case .day: return daily
        case .week: return weekly
        case .month: return monthly
        }
    }
}

/// The first day of a calendar week. The raw values are the configuration file's. `locale` stays `locale` in storage and
/// export; it is resolved only where a calendar is built.
enum WeekStart: String, CaseIterable {
    case locale, monday, tuesday, wednesday, thursday, friday, saturday, sunday

    /// `Calendar.firstWeekday` numbering (Sunday is 1), or `nil` for `locale`.
    var weekday: Int? {
        switch self {
        case .locale: return nil
        case .sunday: return 1
        case .monday: return 2
        case .tuesday: return 3
        case .wednesday: return 4
        case .thursday: return 5
        case .friday: return 6
        case .saturday: return 7
        }
    }
}

/// The settings that travel with an exported configuration. Machine-local ones (logs folder, launch at login) are not here.
struct PortableSettings: Equatable {
    static let defaultRefreshSeconds: TimeInterval = 60
    /// The same rule as `Settings.refreshSeconds`: below this the value is not used.
    static let minRefreshSeconds: TimeInterval = 10
    static func isValidRefreshSeconds(_ seconds: TimeInterval) -> Bool { seconds.isFinite && seconds >= minRefreshSeconds }

    var budgets: Budgets
    var weekStart: WeekStart
    /// Always valid: assigning an invalid interval is ignored, and building from one uses the default.
    var refreshSeconds: TimeInterval {
        didSet { if !Self.isValidRefreshSeconds(refreshSeconds) { refreshSeconds = oldValue } }
    }

    init(budgets: Budgets = Budgets(), weekStart: WeekStart = .locale, refreshSeconds: TimeInterval = defaultRefreshSeconds) {
        self.budgets = budgets
        self.weekStart = weekStart
        self.refreshSeconds = Self.isValidRefreshSeconds(refreshSeconds) ? refreshSeconds : Self.defaultRefreshSeconds
    }
}

/// Everything the configuration file holds. Always valid by construction.
struct Config: Equatable {
    static let currentVersion = 1

    var settings: PortableSettings
    var menuBar: MenuBar

    /// A day and a month `usage-text`, suffixed `d` and `m`, in the menu bar's own color: usable with no budget.
    static let `default`: Config = {
        func usage(_ scope: Scope, _ suffix: String) -> Element {
            Element(type: .usageText, scope: scope, color: .fixedAuto, labelSuffix: ElementLabel(text: suffix, color: .menuBarColor))
        }
        var menuBar = MenuBar()
        menuBar.add(usage(.day, "d"))
        menuBar.add(usage(.month, "m"))
        return Config(settings: PortableSettings(), menuBar: menuBar)
    }()

    /// "Reset to defaults": the default configuration, except that the budgets (which the user typed in) are kept.
    static func reset(keepingBudgetsOf config: Config) -> Config {
        var reset = Config.default
        reset.settings.budgets = config.settings.budgets
        return reset
    }
}

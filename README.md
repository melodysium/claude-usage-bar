# Claude Usage Bar

A tiny macOS menu bar gauge for your [Claude Code](https://claude.com/claude-code) spend:

- a **pie chart** of this month's estimated spend against a monthly cap you choose
- **today's estimated spend** in dollars, right next to it

The pie is colored by whether the month is on pace for the cap, and today's amount by whether today is within its
budget (see [Colors](#colors)). When today is a tenth or more of the month's spend, a thin see-through line in the pie
marks where today's share begins.

Click it for the exact numbers, a **Usage History** window (hourly bars for the last 24 hours, daily bars for the last 30 days,
a month-to-date graph with a daily budget, and monthly bars for up to 12 months), links to your official usage pages,
settings, and an About window.

> Unofficial. Not affiliated with or endorsed by Anthropic.

## Install

You need macOS 13+ and the Xcode command line tools (`xcode-select --install`). `build.sh` builds for
the architecture of your shell (Apple Silicon or Intel).

```bash
git clone https://github.com/melodysium/claude-usage-bar.git
cd claude-usage-bar
./build.sh
open "build/Claude Usage Bar.app"
```

Drag `Claude Usage Bar.app` into `~/Applications` if you want to keep it, then turn on
**Settings… → Launch at login**. The app is only ad-hoc signed (it's built on your machine), so
there's no Gatekeeper prompt when you build it yourself.

On first launch the Settings window opens so you can enter your monthly cap.

## Colors

Each day has a **budget**: the part of your monthly cap not yet spent (before today), shared evenly over the days
left this month including today. Spending exactly that every day lands on the cap at the end of the month.
Today's color compares today's spend with today's budget:

| Spend vs. today's budget | Color |
| --- | --- |
| $0 | blue |
| up to the budget | blue, then green, yellow and orange, in a straight line: orange is exactly on budget |
| over the budget | orange to red, on a log scale: 1x, 2x, 4x, 8x and 16x the budget are evenly spaced, and 16x or more is full red |

Once this month's total is over the cap there is nothing left to share, so every day's budget becomes the cap divided
by the days in the month.

The **pie** uses the same colors for the month: its spend so far against the cap spread evenly over the days so far
(today counted as a whole day). Exactly on pace is orange, and half the pace is halfway from blue to orange. At 2x the
pace the pie is a quarter of the way from orange to red, at 4x halfway, and at 16x full red. The cap is a preference,
not an enforced limit, so spending past it just keeps moving toward red. The pie and today's amount are colored
independently: a month well over pace can still have a blue today.

The **This month** tab of the history window draws the same idea: one bar per day, stacked on the days before
it, colored against that day's budget (earlier days are paler so today stands out). Today's budget is outlined, and while
you are within the cap a dashed line shows the path that ends exactly at the cap. Past the cap the line goes away and the
chart grows taller instead.

## How it works

Claude Code writes every request's token counts to JSONL files under `~/.claude/projects`.
Every minute (configurable) the app reads the log files touched this month, multiplies the tokens by
Anthropic's published list prices (`Sources/Core/Pricing.swift`), and adds them up. Lines are searched in place
in small chunks (only the few that carry token counts are parsed), and after the first scan only newly
appended lines are read, so refreshes stay cheap even while a session is writing. For a 400 MB log
folder the first scan takes about 1.5 seconds and the app stays around 12 MB of heap.

The **Usage History** window reads *every* log file when you open it (or press Reload), about as long again,
and keeps nothing: the totals are dropped when you close the window.

It makes **no network requests** and never touches credentials or your account. The usage links in
the menu just open your browser.

## How accurate is it?

It's an estimate: a gauge, not an invoice.

- Only usage logged **on this Mac** counts. Other computers, claude.ai chats and other apps don't.
- Prices were last reviewed on the date in `Pricing.lastReviewed`. Modeled: cache reads and writes
  (1.25x for 5 minutes, 2x for 1 hour), fast mode, US-only inference (1.1x) and Haiku 5.5's long-prompt
  tier. **Not** modeled: discounts, credits, batch pricing and per-search fees.
- History only reaches back as far as your logs do. Claude Code can delete old
  transcripts (see its `cleanupPeriodDays` setting), and anything it deletes drops out of the history.
- "Today" and "this month" follow your Mac's Gregorian calendar and time zone.
- Messages from models missing in the price table (including newer ones released after the last
  review) are counted as $0 and flagged in the menu, rather than guessed.

In one check against an account's own usage figure, the estimate ran roughly 5% high. For official numbers see
[claude.ai/settings/usage](https://claude.ai/settings/usage) (plans) or
[platform.claude.com/usage](https://platform.claude.com/usage) (API).

## Settings

Click the menu bar item, then **Settings…**:

| Setting | Default | Notes |
| --- | --- | --- |
| Monthly cap (USD) | asked on first launch | What the pie and the daily budgets measure against. |
| Show cents below | $100 | Amounts under this show cents ($12.34); larger ones round to whole dollars. $0 never shows cents, ∞ always does. |
| Refresh every | 1 minute | 30 seconds to 15 minutes. |
| Claude Code logs | `$CLAUDE_CONFIG_DIR/projects`, else `~/.claude/projects` | Choose another folder if yours lives elsewhere. Apps launched from Finder or at login don't see shell variables like `CLAUDE_CONFIG_DIR`, so use this setting instead. |
| Launch at login | off | Only available when running as the `.app`. |

Settings are stored with `UserDefaults` (`~/Library/Preferences/com.melodysium.claude-usage-bar.plist`).

## Updating prices

Edit the table in `Sources/Core/Pricing.swift`, update `Pricing.lastReviewed`, and run `./test.sh` and `./build.sh` again.

## Tests

`./test.sh` compiles `Sources/Core` (everything that does not need AppKit) with the plain-Swift checks in `Tests/`
(streamed duplicate lines, appended and replaced files, cache-write math, price modifiers, unpriced models,
daily budgets and the budget color curve) and runs them in the machine's time zone and in two others. It also fails
if `Sources/Core` imports anything but Foundation, or if a check that used to run no longer does
(`Tests/checks.baseline`; record new checks with `./test.sh --update-baseline`).

## License

[MIT](LICENSE)

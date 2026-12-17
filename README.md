README: 🤖 AI-generated  
Underlying work: 🤖 AI, minimal human oversight  
usage: Sonnet 5.5 · Claude Code · ~145.9M tokens (141.1M cache reads, 3.6M new input, 1.2M output) across 9 sessions + 16 subagents · ~$38.33 est.

---

> **Disclaimer: this project is fully vibe coded.** Claude (via Claude Code) wrote all of the code, tests and docs here.
> The maintainer who directed it has no experience with Swift or macOS app development, and has not reviewed the code
> themself. It builds and passes its own checks (`./test.sh`), and the maintainer uses it, but no human who knows Swift
> has read it. Read the source before you rely on it. Bug reports and pull requests are welcome.

# Claude Usage Bar

A tiny macOS menu bar gauge for your [Claude Code](https://claude.com/claude-code) spend. You choose what it shows:
up to six **elements**, each a text amount, a pie, a ring, a bar or a dot for today, this week or this month. For example:

- a **pie** of this month's estimated spend against a monthly budget, with **today's spend** in dollars beside it
- just the amount left of today's budget
- a plain `$3d $41m` for today and the month, which is what you get before setting any budget

Elements are colored by whether spend is on pace for a budget you set (see [Colors](#budgets-and-colors)). When today is a tenth or
more of a week's or month's spend, a thin line in the outline's color across a pie, ring or bar can mark where today's share begins.

Click it for the exact numbers, a **Usage History** window (hourly bars for the last 24 hours, daily bars for the last 30 days,
a month-to-date graph with a daily budget, and monthly bars for up to 12 months), links to your official usage pages,
settings, and an About window.

> Unofficial. Not affiliated with or endorsed by Anthropic.

## Install

**Building it yourself is the recommended way to install.** The maintainer hasn't bothered with an Apple Developer ID
certificate or notarization yet, so a downloaded copy is blocked by macOS until you work around it (see
[Download a release instead](#download-a-release-instead)). A copy you build on your own machine isn't downloaded, so
macOS doesn't block it.

### Build it yourself

You need macOS 13+ and the Xcode command line tools (`xcode-select --install`). `build.sh` builds for
the architecture of your shell (Apple Silicon or Intel); `./build.sh --universal` builds one app for both.

```bash
git clone https://github.com/melodysium/claude-usage-bar.git
cd claude-usage-bar
./build.sh
open "build/Claude Usage Bar.app"
```

Drag `Claude Usage Bar.app` into `~/Applications` if you want to keep it, then turn on
**Settings… → Launch at login**. The app is only ad-hoc signed (it's built on your machine), so
there's no Gatekeeper prompt when you build it yourself.

### Download a release instead

Each [release](https://github.com/melodysium/claude-usage-bar/releases) has a zip that runs on Apple Silicon and Intel
Macs (macOS 13+) and a `.sha256` checksum file. The app in it is **ad-hoc signed only: it has no Apple Developer ID
signature and isn't notarized**, so macOS Gatekeeper refuses to open it the first time. You can get past that
yourself, but you are choosing to run software macOS couldn't vouch for. Read the source first if that matters to you,
or build it yourself instead.

1. Download the zip from the release page. Optionally also download its `.sha256` file into the same folder and, using
   the exact file names you downloaded, run `shasum -a 256 -c` followed by the `.sha256` file's name (for example
   `shasum -a 256 -c Claude-Usage-Bar-0.1.0-macos-universal.zip.sha256`); it should print `OK`. This only catches a corrupted or incomplete download: the checksum comes from the same page as
   the zip, so it can't prove who made it. Safari unzips downloads and moves the zip to the Trash by default, so keep
   the zip (or turn off "Open safe files after downloading" in Safari's settings) if you want to check it.
2. Unzip it and move `Claude Usage Bar.app` to `~/Applications` (create the folder if you don't have one), or anywhere
   you like.
3. Allow it:
   - **macOS 15 and later:** open the app. macOS says it can't verify it; dismiss that message (choose **Done**, not
     Move to Trash). Then open **System Settings → Privacy & Security**, scroll to **Security**, and click
     **Open Anyway** next to "Claude Usage Bar was blocked", then confirm with your password or Touch ID. The button
     only appears for a while after the blocked attempt, so open the app again if it's gone.
   - **macOS 13 and 14:** Control-click (right-click) the app, choose **Open**, then **Open** again.
   - **Or from Terminal, on any version:** `xattr -dr com.apple.quarantine "<path to Claude Usage Bar.app>"` removes the
     "downloaded from the internet" flag (messages about a missing attribute are harmless), then open the app normally.

You only do this once per download.

### First launch

On first launch a welcome panel offers the default, a few presets that need a budget (Settings then opens on the field
to fill in), a button that asks Claude to suggest budgets for your plan (see
[Ask Claude to suggest budgets](#ask-claude-to-suggest-budgets)) and importing a configuration file.

## Budgets and colors

You can set up to three **budgets** (monthly, weekly, daily) in Settings; each is optional. An element uses the budget
of its own scope if there is one, otherwise the next larger scope's:

| Scope | Budget used, first that applies |
| --- | --- |
| day | the daily budget; else what is left of the weekly budget, shared evenly over the days left in the week, today included; else the same over the month |
| week | the weekly budget; else the monthly budget scaled to a week (`monthly × 7 / days in the month`) |
| month | the monthly budget |

Spending exactly a day's budget every day lands on the weekly or monthly budget at the end of the period. Once a larger
scope's spend is over its budget there is nothing left to share, so a day gets an even slice of the whole.

Elements with the `standard` color compare spend with **pace**: for a week or month, the budget times the share of the
period that has gone by (days so far over days in the period, today counted whole); for a day, the day's budget.

| Spend vs. pace | Color |
| --- | --- |
| $0 | blue |
| up to the pace | blue, then green, yellow and orange, in a straight line: orange is exactly on pace |
| over the pace | orange to red, on a log scale: 1x, 2x, 4x, 8x and 16x the pace are evenly spaced, and 16x or more is full red |

A budget is a preference, not an enforced limit, so spending past it just keeps moving toward red. Elements are colored
independently: a month well over pace can still have a blue today. An element can instead use the menu bar's own color
or a fixed one. Without a budget, `standard` falls back to the menu bar's color, text elements that need a budget show
`?` and graphics show an empty outline.

The **This month** tab of the history window draws the same idea against the monthly budget: one bar per day, stacked on
the days before it, colored against that day's budget (earlier days are paler so today stands out). Today's budget is
outlined, and while you are within the budget a dashed line shows the path that ends exactly at it. Past the budget the
line goes away and the chart grows taller instead. With no monthly budget the bars are plain.

### Ask Claude to suggest budgets

Not sure what to enter? **Ask Claude about my plan**, on the welcome panel and in Settings under the budget fields,
reads your usage history and opens a new chat in the Claude desktop app with a prompt already filled in. Nothing is sent
until you read it and press Enter. The prompt holds your monthly totals and your last 30 days of estimated spend, so it
shows Claude only what you see in the History window, and only once you send it. It asks Claude to find out which plan
you're on, look up that plan's current official limits and estimate budgets in the same dollars this app shows. Plans
don't publish limits in dollars, so those are estimates; an account with a clear monthly dollar limit gets that limit. Claude gives its estimate and the
JSON in the same reply, names the numbers it is least sure of and mainly waits for you when it can't tell which plan
you have.

Claude ends with a JSON block. Copy it and click **Paste** in Settings: the app checks that it is valid and asks
before replacing your settings. The prompt tells Claude to change only the budgets, but the app does not enforce that,
so read the block before you paste it. A 5-hour usage window can't be saved, because budgets are per day, week and
month. Without the Claude desktop app (or if it won't open the link), the button offers to copy the prompt and open claude.ai for you to paste it into.

## How it works

Claude Code writes every request's token counts to JSONL files under `~/.claude/projects`.
Every minute (configurable) the app reads the log files touched this week or month, multiplies the tokens by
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
| Monthly, weekly, daily budget (USD) | not set | What elements fill and color against; see [Budgets and colors](#budgets-and-colors). |
| Week starts on | system default | Any weekday. Weeks are calendar weeks. |
| Refresh every | 1 minute | 30 seconds to 15 minutes. |
| Edit menu bar… | a day and a month amount | Add, remove, reorder and duplicate elements and edit each one's scope, color, labels, cents rule and marker. Edits show in the menu bar at once. |
| Configuration | | Presets, import and export (a `.json` file), copy and paste (the clipboard), and reset to defaults, which keeps your budgets. Import, paste, presets and reset ask first and offer to export the current configuration; there is no undo. |
| Claude Code logs | `$CLAUDE_CONFIG_DIR/projects`, else `~/.claude/projects` | Choose another folder if yours lives elsewhere. Apps launched from Finder or at login don't see shell variables like `CLAUDE_CONFIG_DIR`, so use this setting instead. |
| Launch at login | off | Only available when running as the `.app`. |

The menu bar elements, budgets, week start and refresh interval make up the **configuration**, stored as JSON in
`UserDefaults` (`~/Library/Preferences/com.melodysium.claude-usage-bar.plist`, key `menuBarConfig`) and exchanged in the
format described in [docs/config-format.md](docs/config-format.md). The logs folder and launch at login are specific to
one Mac and are not part of it. Earlier builds' monthly cap and cents settings are not migrated.

## Updating prices

Edit the table in `Sources/Core/Pricing.swift`, update `Pricing.lastReviewed`, and run `./test.sh` and `./build.sh` again.

## Tests

`./test.sh` compiles `Sources/Core` (everything that does not need AppKit) with the plain-Swift checks in `Tests/`
(streamed duplicate lines, appended and replaced files, cache-write math, price modifiers, unpriced models,
daily budgets and the budget color curve, readings and element rendering, the configuration codec and store) and runs
them in the machine's time zone and in two others. It also fails if `Sources/Core` imports anything but Foundation or
reads ambient state such as the clock, if a calendar is built outside `Periods.swift`, if an unlisted file writes the
configuration, or if a check that used to run no longer does
(`Tests/checks.baseline`; record new checks with `./test.sh --update-baseline`).

## Trying a build without touching your settings

To run a fresh build next to the app you already use, give a copy its own bundle ID. It then has separate preferences
(and shows its own menu bar item), so your settings are never changed:

```bash
./build.sh
rm -rf /tmp/CUB-try.app && cp -R "build/Claude Usage Bar.app" /tmp/CUB-try.app
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.melodysium.claude-usage-bar.try" /tmp/CUB-try.app/Contents/Info.plist
codesign --force --sign - /tmp/CUB-try.app
open -n /tmp/CUB-try.app    # first launch shows the welcome panel
```

Afterwards, quit it and forget its preferences with `defaults delete com.melodysium.claude-usage-bar.try`.

## License

[MIT](LICENSE)

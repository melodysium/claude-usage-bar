# Claude Usage Bar

A tiny macOS menu bar gauge for your [Claude Code](https://claude.com/claude-code) spend:

- a **pie chart** of this month's estimated spend against a monthly cap you choose
- **today's estimated spend** in dollars, right next to it

Click it for the exact numbers, links to your official usage pages, settings, and an About window.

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

## How it works

Claude Code writes every request's token counts to JSONL files under `~/.claude/projects`.
Every minute (configurable) the app reads the files modified this month, multiplies the tokens by
Anthropic's published list prices (`Sources/Pricing.swift`), and adds them up. Files are read in
chunks, and after the first scan only newly appended lines are read, so refreshes stay cheap even
while a session is writing.

It makes **no network requests** and never touches credentials or your account. The usage links in
the menu just open your browser.

## How accurate is it?

It's an estimate: a gauge, not an invoice.

- Only usage logged **on this Mac** counts. Other computers, claude.ai chats and other apps don't.
- Prices were last reviewed on the date in `Pricing.lastReviewed`. Modeled: cache reads and writes
  (1.25x for 5 minutes, 2x for 1 hour), fast mode, US-only inference (1.1x) and Haiku 5.5's long-prompt
  tier. **Not** modeled: discounts, credits, batch pricing and per-search fees.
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
| Monthly cap (USD) | asked on first launch | What the pie measures against. |
| Refresh every | 1 minute | 30 seconds to 15 minutes. |
| Claude Code logs | `$CLAUDE_CONFIG_DIR/projects`, else `~/.claude/projects` | Choose another folder if yours lives elsewhere. Apps launched from Finder or at login don't see shell variables like `CLAUDE_CONFIG_DIR`, so use this setting instead. |
| Launch at login | off | Only available when running as the `.app`. |

Settings are stored with `UserDefaults` (`~/Library/Preferences/com.melodysium.claude-usage-bar.plist`).

## Updating prices

Edit the table in `Sources/Pricing.swift`, update `Pricing.lastReviewed`, and run `./test.sh` and `./build.sh` again.

## Tests

`./test.sh` compiles the pricing and scanner code with the plain-Swift checks in `Tests/main.swift`
(streamed duplicate lines, appended and replaced files, cache-write math, price modifiers, unpriced models).

## License

[MIT](LICENSE)

# Ask Claude about my plan: requirements and design

A button on the welcome panel and under the budget fields in Settings. It opens a Claude chat that works out budgets for
the user's plan from their own usage history, and the answer is saved through the existing Paste action.

## Requirements

1. The button is on the welcome panel (between the presets and the import button) and in Settings, under the budget
   fields.
2. Clicking it reads the usage history, builds a prompt and opens it in the Claude desktop app as a new chat. The prompt
   is filled in, not sent: the user reads it and presses Enter.
3. The prompt asks Claude to learn the user's plan, to look up its current official limits on the web, and to estimate
   monthly, weekly and daily budgets in the dollars this app shows. Where the account has a clear monthly dollar limit
   (a work account with a spend cap), Claude uses it without asking. Otherwise, once it knows the plan, it gives its
   estimate, a few lines of reasoning, the softest numbers and the complete JSON in the same reply, and the user can
   paste it, edit a value in the app or ask for changes. It waits for an answer first only when the plan is unknown or
   ambiguous. The extra turn is dropped because the user reads the estimate and the softest numbers before pasting;
   Paste then validates the format and asks before saving (it shows no diff, see Unverified).
4. The answer is one JSON block with the budgets, plus the current week start and refresh interval. The prompt tells
   Claude to change only the budgets and to keep a budget's current value when it cannot estimate one (null would clear
   it). The user copies the block and uses Settings → Paste, which validates it and asks before replacing the settings.
   The app does not check that only budgets changed.
5. Without the Claude desktop app (or if it won't open the link), the user is asked whether to copy the prompt and open claude.ai instead. Nothing is
   copied or opened without that yes.
6. The subscription price is not used as the budget (the user's subscription may be discounted). A 5-hour usage window
   cannot be saved, since budgets exist only per day, week and month; the prompt says to explain it and carry on.

## Design

- `Sources/Core/PlanPrompt.swift` builds the prompt and the link. It is pure: history, settings, date and calendar are
  arguments. `Sources/App/PlanHelper.swift` reads the history off the main thread (the same scan as the History window),
  opens the link with `NSWorkspace` and handles the fallback.
- **Link:** `claude://claude.ai/new?q=<percent-encoded prompt>`, documented in Anthropic's "Open Claude desktop with a
  link" article. The desktop app cuts `q` at about 14,000 characters; `PlanPrompt.maxCharacters` is 12,000, and the
  prompt is bounded by 12 months and 30 days of history (the worst case measured is about 4,600 characters of prompt and 6,500 of link).
- **Why Paste and not a URL scheme for the answer:** Paste already validates (`ConfigCodec`), lists problems with their
  paths and asks before saving. A `claudeusagebar://` scheme would add an Info.plist entry and a second path that writes
  budgets, and a plain chat can't open a link by itself anyway.
- **Why the answer repeats the week start and refresh interval:** a present `settings` group takes their defaults when
  they are left out (see [the file format](../../config-format.md#what-import-does)), so a budgets-only answer would
  reset them. A test imports the prompt's own template and checks that nothing but budgets changes when it is pasted back unedited.
- **Why history is in the prompt:** a chat cannot read this app's data. The prompt carries monthly totals and the last 30
  days with usage, which is what the History window shows.

## Unverified

- Whether `claude://claude.ai/new?q=` is accepted at roughly 4,000 to 5,000 characters of link in every macOS version.
  It was checked only that macOS routes the link to Claude.app.
- The claude.ai fallback: the app copies the prompt and opens `https://claude.ai/new`; no prefill link is documented for
  the web, so it relies on the user pasting.
- Whether Claude's answer stays within the budgets. Paste's confirmation shows no diff, so a changed menu bar or
  setting would be accepted if the user does not notice it. Showing the changed values in that dialog would close this.
- How well Claude follows the prompt (asks for the plan only when it is unclear, searches, gives the JSON at once). The prompt is tested
  for its data and its answer format, not for Claude's behavior.

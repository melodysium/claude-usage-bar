# Menu bar customization: requirements

Status: settled 2026-12-04, implemented the same day. The design is in [design.md](design.md). Ideas considered and dropped
are under [Rejected](#rejected).

Read this if you are designing or implementing configurable menu bar elements. For how budgets and colors work
today, see [README.md](../../../README.md#colors) and `Sources/Core/Budget.swift`.

## Goals

Let the user choose what the menu bar item shows, instead of the fixed "pie + today's dollars":

- add, remove, reorder and edit menu bar elements
- import, export (to a file or the clipboard) and reset that configuration

## Out of scope (for now)

- configuring the "standard" budget-to-color mapping, or a mapping per element
- scopes other than day, week and month (hourly, N days/weeks/months)
- deriving limits from the user's Claude account; budgets stay manually entered
- the `sparkline` display type (needs history across several periods)
- migrating settings from earlier builds (this is still a single-device project)

## Concepts

- **Element**: one thing drawn in the menu bar item (a pie, a text, ...). The item holds an ordered list of them.
- **Scope**: the period an element measures: `day`, `week` or `month`.
- **Budget**: a dollar amount per scope, set globally in settings (not per element). See [Budgets](#budgets).
- **Pace**: what the period's spend is compared with for coloring. Same idea as today's `Budget.monthRatio`.

## Menu bar item

- There is **one** status item. Its image is composed from the elements, left to right in list order. (Several
  status items would risk being hidden when the menu bar is crowded.)
- 0 to 6 elements. With 0 elements the item shows a fallback glyph, so the dropdown stays reachable.
- Spacing between elements is fixed at 5 pt, always. A label's own spaces (see Labels) add to it. Sizes of graphic
  elements are fixed per type.

### Display types

| `type` | Shows | Needs a budget |
| --- | --- | --- |
| `usage-text` | spend in the scope, as dollars | only for `standard` color |
| `budget-text` | the scope's budget, as dollars | yes |
| `percent-text` | spend as a percent of budget (`250%`; capped at `9999%`) | yes |
| `remaining-text` | budget minus spend; negative when over (`-$3`) | yes |
| `pie` | circle filled clockwise to spend / budget (capped at full) | yes |
| `ring` | the same as `pie`, drawn as a donut | yes |
| `bar-horizontal` | bar filled to spend / budget | yes |
| `bar-vertical` | the same, vertical | yes |
| `dot` | a small solid circle; only its color carries information | only for `standard` color |

### Element properties

| Property | Values | Applies to | Default |
| --- | --- | --- | --- |
| `type` | see above | all | required |
| `scope` | `day`, `week`, `month` | all | required |
| `color` | `{mode: "standard"}` or `{mode: "fixed", value: "auto" \| "#RRGGBB"}` | all | `standard` |
| `labelPrefix`, `labelSuffix` | `{text, color: "none" \| "element"}` | all | `{text: "", color: "none"}` |
| `centsBelow` | `0` (never), a dollar amount, or `"always"` | text types except `percent-text` | `100` |
| `marker` | `"today"` or `"none"` | `pie`, `ring`, `bar-horizontal`, `bar-vertical` with scope `week` or `month` | `"none"` |

- **Color.** `standard` is today's blue → orange → red curve, applied to spend vs. pace. `fixed` with `auto` uses the
  menu bar's own label color. `fixed` with `#RRGGBB` (no alpha) is used as is on light and dark menu bars, with no color-space or brightness
  adjustment. Import accepts either case and the app stores and exports it in lowercase (`#a1b2c3`); the short form
  `#abc` and forms with alpha are rejected.
  Without a resolved budget, `standard` falls back to `auto`.
- **Labels.** Text is shown exactly as written; whitespace is significant and is not trimmed. `color: "element"` draws
  the label in the element's color, `"none"` in the menu bar's own color. No custom label colors for now.
  Example: `D: $3 / W: $11` is a day element with suffix `" / "` followed by a week element with prefix `"W: "` (and
  prefix `"D: "` on the first).
- **Cents.** Text amounts show cents below the threshold (`$12.34`) and whole dollars at or above it, as
  `Format.dollars` does today. `0` never shows cents; `"always"` always does.
- **Marker.** A thin line, in the outline's own color (the menu bar's label color), that marks where today's share of the fill begins: from the center to the edge
  of a `pie` or `ring`, across the width of a `bar-horizontal` or `bar-vertical`. It is shown only when today is at
  least a tenth of the scope's spend (`Budget.isTodayNotable`). It is only drawn when the element itself renders, which
  for all four of these types already needs a budget (the line sits where today's share begins, as a fraction of the
  budget). Without a budget the element is an empty outline and the marker setting has no effect.
- **Week.** A calendar week starting on the global `weekStart` setting (default: the locale's first weekday; any
  weekday can be chosen).

### Rendering without a budget

When an element needs a budget and none resolves for its scope (see [Budgets](#budgets)):

| Element | Rendering |
| --- | --- |
| `usage-text` | the spend, in the menu bar's color |
| `budget-text`, `percent-text`, `remaining-text` | the placeholder `?` |
| `pie`, `ring`, `bar-*` | an empty outline |
| `dot` | a neutral dot |

This is never an error and never blocks closing settings. The settings panel marks the element's row with a ⚠ and a
link to the budget field that would fix it.

## Budgets

Three optional amounts in USD, set in settings: `monthly`, `weekly`, `daily`. There is no per-element budget. A
budget the user leaves empty is "not set".

An element's budget comes from its own scope if set, otherwise from the next higher scope that is set:

| Scope | Resolution, first that applies |
| --- | --- |
| `day` | 1. `daily`, used as is. 2. `weekly`: what is left of it, shared evenly over the days left in the week, today included. 3. `monthly`: the same over the month (today's behavior, `Budget.today`). 4. none. |
| `week` | 1. `weekly`. 2. `monthly`, flat: `monthly × 7 / days in this month`. 3. none. |
| `month` | 1. `monthly`. 2. none. |

- Once a higher scope's spend is over its budget there is nothing left to share, so a day gets an even slice of the
  whole (`weekly / 7`, `monthly / days in month`), as today.
- **Pace** for coloring: for `week` and `month`, the budget times the elapsed share of the period (days so far,
  today counted whole, over days in the period); for `day`, the day's budget. Fill and `budget-text` use the budget
  itself.
- Any amount must pass the existing validity check (finite, `0.01 … 1,000,000,000`).

## Tooltip, accessibility and dropdown

- The menu bar item has **one** tooltip and one accessibility label (the elements are one image on one button).
  They describe only the scopes that have an element, once each, in element order, e.g.
  `Claude usage (estimated): $3 today (budget $12), $41 this month`. Budget parts are omitted when there is no budget.
- The dropdown's usage lines follow the same rule: a Today, This week or This month line for each scope present,
  and none for scopes without an element. With no elements it shows no usage lines.
- Dollar amounts in the tooltip and dropdown use the `centsBelow` of the first text element of that scope, else
  `100`.
- The History window ignores all of this and always uses the `100` rule. Its This month tab draws
  plain bars with no budget coloring when no monthly budget is set.

## Settings: elements editor

- add, remove, reorder and duplicate elements; edit every property above
- edits apply to the menu bar item immediately (there is no draft, Apply or Cancel), so the menu bar item itself is the
  preview; the editor draws no separate preview
- the budget fields and the week start setting
- ⚠ rows for elements whose budget is missing, with a link that focuses the field
- adding a 7th element is blocked with an explanation

## Configuration file (JSON)

One format serves export, import and the clipboard. Keys are camelCase, enum values kebab-case.

```json
{
  "version": 1,
  "settings": {
    "budget": { "monthly": null, "weekly": null, "daily": null },
    "weekStart": "locale",
    "refreshSeconds": 60
  },
  "menuBar": {
    "elements": [
      {
        "type": "usage-text", "scope": "day",
        "color": { "mode": "fixed", "value": "auto" },
        "centsBelow": 100,
        "labelPrefix": { "text": "", "color": "none" },
        "labelSuffix": { "text": "d", "color": "none" }
      },
      {
        "type": "usage-text", "scope": "month",
        "color": { "mode": "fixed", "value": "auto" },
        "centsBelow": 100,
        "labelPrefix": { "text": "", "color": "none" },
        "labelSuffix": { "text": "m", "color": "none" }
      }
    ]
  }
}
```

(That is the default configuration.)

- `weekStart`: `"locale"` or `"monday"` … `"sunday"`.
- **Portable settings only.** Not in the file: the logs folder and launch at login, which are specific to one machine.
- **Export** writes every field explicitly, with `null` for unset budgets.
- **Import** accepts omitted fields (documented defaults apply). For top-level groups, an absent group is left
  unchanged; a present `menuBar` replaces the whole element list. Inside `settings.budget`, `null` clears a budget and
  an absent key leaves it unchanged. Inside a present `settings`, an omitted `weekStart` or `refreshSeconds` takes its
  default. A missing `version` is read as the latest version.
- **Validation is atomic.** If anything is invalid, nothing is applied and every problem is listed with its JSON
  path. Unknown keys are ignored with a warning. An unknown `version` is rejected.
  A property that does not apply to its element's type is dropped with a warning and is not stored.
- Import asks for confirmation, with the same "export current config first" option as reset. The app keeps no backup
  and has no undo: an export is the only way back to the configuration being replaced.

## Import, export, clipboard

- Export to a `.json` file; import from one.
- Copy the config to the clipboard as JSON; paste JSON from the clipboard. Pasting goes through the same validation
  and confirmation as import.

## Reset to defaults

- Restores the menu bar elements and the other portable settings to the default configuration, except the budgets,
  which the user typed in and are kept.
- A confirmation dialog with three buttons: **Reset**, **Export current config first…** and **Cancel**. Exporting
  returns to the dialog; it does not reset by itself.

## First launch, default and presets

- The default configuration is immediately usable with no budget: a day and a month `usage-text`, suffixed `d` and
  `m`, in the menu bar's own color (no color until a budget exists).
- First launch (no stored config) opens a **welcome panel**: a brief explanation, the default, and a few presets
  that need a budget. Choosing a preset applies it, closes the panel and opens Settings with the budget field it needs
  focused. The panel also offers importing a config file.
- Proposed presets (final list is a design decision):

| Preset | Elements | Needs |
| --- | --- | --- |
| Classic | month `pie` + day `usage-text`, both `standard` color | monthly |
| Daily | day `usage-text`, `standard` color | daily (or weekly, monthly) |
| Weekly | week `bar-horizontal` + week `usage-text`, `standard` color | weekly (or monthly) |
| Left today | day `remaining-text` with suffix `" left"`, `standard` color | daily (or higher) |

- Presets show cents below $10 on their text elements (`centsBelow` 10), so larger amounts read as whole dollars.
- Presets are also available later from Settings, with the same confirmation as import.
- **A stored configuration that fails validation** (corrupt, or written by a newer version) is not first launch. The app
  runs on the default configuration without the welcome panel and leaves the stored text untouched until the user's
  first change or import replaces it.

## Other changes this implies

- UI and README wording changes from "monthly cap" to "monthly budget".
- The dropdown no longer always shows Today and This month (see above).
- The Settings window's single "Show cents below" slider (and its easter egg) moves to the element editor: the easter egg shows in an element's own form when that
  element's cents setting is `always`.

## Notes for design

- The scanner reads only files touched this month (`UsageScanner.summary`); a week that starts last month needs more.
- One codec should serve `UserDefaults` storage, export, import and the clipboard.
- Shipping a JSON Schema for the format would give editors validation and completion.
- AppKit's `NSColorWell` and color panel should cover color picking, with a hex field beside it.

## Rejected

### Sync settings with a file

Rejected 2026-12-04. The app only reads logs on the local machine, so each machine has its own usage and its own
sensible limits. A single config mirrored across machines would rarely fit more than one of them. Export, import and
the clipboard remain for moving or backing up a config by hand; importing budgets is optional.

If it is ever revisited, the design worked out was: the file mirrors the app's own store (a missing file never breaks
the app); enabling asks which side wins when both exist; edits write through and external changes apply live; an
invalid file is ignored and never overwritten; writes happen in place so symlinked dotfiles stay symlinks; the
switch and path stay machine-local.

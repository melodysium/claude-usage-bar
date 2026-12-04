# Menu bar customization: design

Status: final, 2026-12-04; implemented on 2026-12-04 (steps 0–10 below). The requirements are in
[requirements.md](requirements.md) and are not repeated here.

Read this if you are implementing configurable menu bar elements. It says what to build, in what order, and why the
shape was chosen. Commit conventions are in [AGENTS.md](../../../AGENTS.md).

## Shape in one paragraph

The scanner reports spend **per day** and knows nothing about the configuration. A pure layer turns that, the
configuration and a calendar into **readings** (spend, budget, pace per scope), then into **resolved elements** (what each
element shows). The tooltip, accessibility label and dropdown lines are written from the same readings, and the status
image and ⚠ rows from the resolved elements, so none of them computes its own spend or budget and they cannot
disagree. The configuration is one typed value held by an injectable store, which is its only
writer, and persisted as the same JSON that import and export use. The settings editor is SwiftUI hosted in AppKit and
writes to the store on every edit; the menu bar item is its preview. [Boundaries](#boundaries) says who owns what.

## Decisions

| Topic | Decision |
| --- | --- |
| Source layout | `Sources/Core` (Foundation only) and `Sources/App` (AppKit, SwiftUI). `test.sh` compiles `Core` and fails if any `import` in it is not `Foundation` (an allow-list, since a deny-list would miss `Cocoa` or `CoreGraphics`); `build.sh` compiles everything. Replaces the hand-listed file set. |
| Scanner output | `UsageSummary.days: [Date: Double]` plus `coversFrom`; `today` and `month` are derived. Scans files touched since the earlier of the week start and the month start. `unpricedMessages` stays month-only. |
| Calendar | One factory (`Periods`) replaces the three `Calendar` constructions. The `"locale"` week start comes from `Calendar.autoupdatingCurrent.firstWeekday`, passed in as an `Int` so tests need no locale. |
| Config | `Config` value type, budgets as `Double?`. `ConfigStore(defaults:)` is injectable, the only writer of the `Config`, persists one JSON string under a new key, and posts one notification per commit. `Settings` keeps only machine-local state (logs folder, login item). |
| Element rules | `ElementType.traits` is one exhaustive `switch` giving applicable properties, budget need and no-budget rendering. The codec, editor rows, ⚠ rows and the no-budget renderer all read it. `marker` applies to `pie`, `ring`, `bar-horizontal` and `bar-vertical` with scope `week` or `month`. |
| Limits | The 6-element limit lives in the pure `MenuBar` model (`private(set) elements`, add, remove, move, duplicate). The UI only reads `canAdd`. |
| Rescans | `AppDelegate` gates rescans on `ScanInputs` (logs folder, resolved first weekday, time zone, refresh interval; resolved values, not the config's `"locale"`). Elements, labels and budgets re-render only, so typing in a label never rescans. |
| JSON | Hand-written validator over `JSONSerialization` output that collects every problem with its JSON path. An ordered emitter writes structure and indentation in the requirements' key order; leaves go through `JSONSerialization` fragments with `.withoutEscapingSlashes`. A test pins the default config byte for byte. |
| Import | Atomic. A missing `version` is read as the latest. An omitted `weekStart` or `refreshSeconds` inside a present `settings` takes its default. An inapplicable property is dropped with a warning and never stored. Warnings, as well as problems, are listed in the confirmation dialog. |
| Formatting | `Format.dollars` has no default argument and compares magnitude, so `-3` reads `-$3`. History uses a `Format.historyCents = 100` constant, including `HistoryWindow.swift:241`. |
| Cents rule | Tooltip and dropdown amounts use the `centsBelow` of the first text element of that scope that has the property (`percent-text` does not), else 100. |
| Layout | A fixed 5 pt gap between elements, always. A label's own spaces add to it by being drawn. The gap is a constant local to `StatusImage`, not a `Core` function. |
| Easter egg | Shown in an element's own form when its cents setting is `always`. `EasterEgg.swift` and `huh.png` stay. |
| Editor | SwiftUI in `NSHostingController`, with the workarounds under [Editor](#editor). |
| Editing | Live write: every edit goes straight into `ConfigStore`, so there is no draft, Apply or Cancel. There is no separate preview in the editor; the menu bar item shows the result, with the no-budget renderings when no budget is set. |
| Stale scan | A scope whose start is before the summary's `coversFrom` (or whose time zone differs) has a pending reading. Resolve draws pending as `…` for text and an empty outline for graphics, the same as before the first scan, so the image stays a pure function of summary and config and a partial total is never shown as complete. |
| Stored config | Absent means first launch (welcome panel). Present but invalid or of a higher version means the in-memory default, no welcome, and the stored text left untouched until the first commit replaces it. |

## Data flow

```
logs ─ UsageScanner ─▶ UsageSummary(days, coversFrom)
                              │            Config ◀── ConfigStore ◀── editor, import, presets
                              ▼              │
              Periods + Readings (pure) ◀────┘
                      │
          ┌───────────┴────────────┐
          ▼                        ▼
   Resolve ─▶ [ResolvedElement]   Descriptions ─▶ tooltip, accessibility, dropdown lines
                      │
                      ├▶ StatusImage (AppKit drawing)
                      └▶ ⚠ rows (editor)
```

Everything above `StatusImage` is in `Core` and covered by `test.sh`. Drawing and the editor are not, so they stay thin:
`ResolvedElement` carries fill fraction, color (`menu bar`, `curve`, `fixed`), prefix, suffix, text and the scope of a
missing budget (what the ⚠ row shows), and the editor only binds to `MenuBar` methods. `ResolvedElement` exists as the
plain-data seam between tested `Core` and untested drawing; the tooltip and dropdown do not read it, because they
describe scopes, not elements. There is no separate warnings module.

## Boundaries

These constrain the steps under [Order](#order). Change one only by changing this section first.

**Ownership**

- `ConfigStore` is the only writer of the `Config` and of its stored string, on the main thread. The editor, import,
  paste, reset, presets and the welcome panel all go through it. The stored string uses a new key; the legacy keys
  (`monthlyLimit`, `refreshSeconds`, `centsBelowIndex`) are neither read nor deleted.
- `Settings` is the only writer of machine-local state. It is never in `Config` or the export.
- `AppDelegate` owns the latest `UsageSummary`, the scan lifecycle and the status item. The editor and History only
  read. History has its own scanner instance.
- `MenuBar` enforces the 6-element limit, and anything built from JSON goes through the same constructors. `Element`'s
  constructor, using `traits`, is the one place that drops inapplicable properties; changing an element's type drops
  them and switching back does not restore them.

**Effects and publication**

- In `Core`, only `UsageScanner` (file reads and its cache) and `ConfigStore` (`UserDefaults` and one notification) have
  effects. Everything else is pure. Pasteboard, panels, windows, timers and drawing are in `App`.
- One publication is one `ConfigStore` commit: a complete validated `Config`, one write, one notification. Import,
  paste, reset and presets replace the whole `Config` in one commit, never field by field, so no render or rescan sees
  half an import. UI follow-ups (open Settings, focus a field, close welcome) come after the commit.
- Exporting does not mutate anything and does not imply a reset. A failed file or clipboard write is reported.

**Representations**

- The stored JSON and the typed `Config` are authoritative. The validator runs on the raw `JSONSerialization` output
  before any normalization: booleans (`CFBoolean`) before numbers, finite and in range before `Double`, `"always"` as
  its own case (never `.infinity` in JSON), colors kept as lowercase `#rrggbb` text (case is the only normalization) or `auto` and never round-tripped
  through `NSColor`, labels untrimmed, `weekStart` kept as `"locale"` or a weekday (the resolved `Int` is never stored or
  exported), and `null` told from absent.
- `Periods`, `Readings`, `ResolvedElement`, descriptions, ⚠ rows and the image are derived and never stored.
- `UsageSummary.days` is keyed by start of day in the scan's calendar and holds only days at or after `coversFrom`
  (cached files can hold older, incomplete days). `coversFrom` is a day start, and the summary carries the
  `ScanInputs` it was made for.
- Period math uses `summary.updated` as "now". `Core` never calls `Date()`.
- Import is a pure function of the current `Config` and the raw bytes, returning the new `Config`, problems and
  warnings. The bytes are read once, from the file or the pasteboard. On confirm, apply only if the store's `Config`
  still equals the one it was computed from; otherwise recompute and confirm again.
- Row identity for the editor's list lives in an `App` model, not in `Config` or the JSON.

**Lifecycle**

- Scans never cancel and have no deadline. Requests made during a scan merge into one follow-up. A scan only reads, so
  a failure never leaves a committed effect.
- `Config` states: absent, stored and valid, or stored and invalid (see Decisions). Only a commit moves it to stored.
  Closing the welcome panel without choosing commits the default.
- At most 6 elements in every observable state. With 0 elements the status item stays and shows the fallback glyph.

**Recovery**

- Import, paste, reset and presets are destructive and have no undo or backup. An export is the only way back, which is
  why "export current config first" exists. Reset keeps the budgets as they are at confirm time. An invalid stored
  string is left untouched until the first commit.

**Leaks**

- `Core` has no UI types (`NSColor`, `NSImage`, SwiftUI), and `ConfigStore`'s API speaks `Config`, not `UserDefaults`.
- No `Core` code reads `ConfigStore`, `Settings`, the clock, the locale or the time zone. Those enter at the `App` edge
  as plain values (`Format.dollars` takes its cents threshold as a parameter).
- Views compute no budgets or colors; they bind to `MenuBar` and `ConfigStore`.
- `ConfigStore` and `Settings` post different notifications, and nothing listens to one expecting the other.

## Editor

SwiftUI, because it is far less code for a reorderable list with per-type rows, and the app already hosts SwiftUI in
the History window. A spike (a throwaway app, not kept in the repo) found it workable on macOS 26 with these workarounds:

- Set `hosting.sizingOptions = [.preferredContentSize]`. The default clamps the window narrower than the form.
- Close `NSColorPanel.shared` in `windowWillClose`. An open panel keeps the window alive and can be left dangling.
- Do not use `@State`: it fails to compile with command-line-tools `swiftc` (missing `SwiftUIMacros` plugin). Use an
  `ObservableObject` in `@StateObject`. This also means the editor needs an app-layer model that subscribes to the
  store's notification, because `Core` stays Foundation-only.
- Keep view bodies small; a large `HStack` body hit "unable to type-check in reasonable time".
- A focus request to a hidden row is silently dropped. Select the element and let its row appear before focusing.
- Show dialogs and file panels as sheets on the window (`NSAlert`, `NSOpenPanel`, `NSSavePanel`), all via AppKit.

The spike also drew an in-window preview image, which needed an `.id(colorScheme)` workaround to redraw on appearance
changes. With live writes the menu bar item shows the result, so the preview and that workaround are dropped.

Measured on that spike (footprint, macOS 26, a bare accessory app is about 15 MB): opening an AppKit window added about
12 MB and a SwiftUI one about 18 MB; neither returned to baseline after closing. The same control set was about 186
lines in AppKit and 136 in SwiftUI. The README's "about 12 MB heap" is a different metric from footprint, so measure the
real app the same way before and after (see [Order](#order)).

## Order

Each step builds and passes `./test.sh`. Commit style is in [AGENTS.md](../../../AGENTS.md).

0. Move files into `Core` and `App`, glob `build.sh` and `test.sh`, add the import guard, split `Tests/main.swift` into
   a support file plus one file per area. Fix links. Take a baseline footprint of the real app.
1. `Periods` and the single calendar factory. Make `Format.dollars` explicit and sign-aware, add the History constant.
   `main.swift` passes `Settings.centsBelow` for now so the slider keeps working.
2. Rename the `daily` parameters of `Budget.swift` in period terms so the same function serves the weekly-to-day and
   monthly-to-day cases, and add the week functions. Split the file only if it becomes unwieldy.
3. Scanner returns `days` (only days at or after `coversFrom`), `coversFrom` and the `ScanInputs` it used. Measure scan
   time and footprint before and after widening the scan; if it regresses, derive the start from the scopes actually
   present.
4. `Config`, `MenuBar`, traits, `ConfigStore` (including the stored-invalid state), the emitter and the import walker
   (including the `CFBoolean` check, since `JSONSerialization` returns `NSNumber` for both booleans and numbers). Not
   wired yet.
5. `Readings` (including the pending state), `Resolve` (including the missing-budget scope), `Descriptions`, `Presets`
   (pure data; a preset's `fieldToFocus` is nil when the budget it needs is already set). `Presets` and the ⚠ link share
   one function for which budget field fixes a scope.
6. Wire the app: `ScanInputs`, new status image drawing all nine types, per-scope dropdown lines, the zero-element glyph,
   three budget fields and a week-start control, and History's no-budget mode (below). The slider and easter egg go here.
   Do not remove a `Settings` key before its callers are rewritten.
7. Configuration actions: import, export, copy, paste, reset (the three-button dialog) and presets from Settings.
8. Welcome panel (default, presets, Import). Closing it without choosing stores the default.
9. The SwiftUI editor. Release the window and close the color panel on close, then measure footprint again.
10. Docs: README (Colors, Settings, budget wording, memory figure), About text, a config format reference, and the
    requirements status. A JSON Schema file is optional and the first thing to drop.

Steps 6 to 9 remove the cents slider before the editor replaces it. Land them together, or accept the gap explicitly.

## History without a monthly budget

`MonthToDateView` takes a non-optional `limit` and uses it for the header total, the over-budget test, the chart's top,
the y axis, the budget track and each day's color (via `Budget.Day.budget` and `ratio`). With no monthly budget it draws
plain bars in a neutral color, no budget box, track or note, a total-only header, and a chart top of the total plus a
margin. `Budget.Day.budget` and `ratio` become optional and `HistoryView` passes `Double?` (lines 78 to 81). This is
roughly 40 to 70 changed lines, an estimate from reading the view rather than a measurement. History should also
observe the store, so editing the budget while it is open refreshes it.

## Risks and unverified

- **macOS 13.** The spike ran on macOS 26. List drag reorder, `ColorPicker`, `@FocusState` and `sizingOptions` are
  unverified on macOS 13, the app's stated floor. The project targets its author's own machine first, so macOS 13 is
  best effort and will not be checked unless someone reports a problem.
- **Real interactions.** Mouse drag reorder, mouse use of the color panel, light/dark switching of the actual menu bar and
  `NSAlert.runModal()` from the view were not exercised.
- **Scan cost.** Widening the scan to the week is unmeasured (step 3 measures it).
- **Two config homes.** `ConfigStore` (portable) and `Settings` (machine-local) both exist. A new setting must go in
  the right one; `ScanInputs` joins their notifications.
- **Untested drawing.** The nine drawing paths and the layout have no automated tests. Keep `ResolvedElement` thin and
  check by hand. A pure measure-and-layout layer (elements to positioned frames) would close this and was left out as
  not required.
- **No undo.** Live writes, import and reset all replace the configuration with no backup; only a prior export
  recovers it (see [Boundaries](#boundaries)).
- **Weak assumptions.** `weekStart: "locale"` was only checked on one machine. Existing installs ignore the old
  `monthlyLimit` key and see the welcome panel, which matches "no migration".

## Alternatives considered

- **Keep the static `Settings` facade, scanner returns fixed today/week/month totals.** Smallest change, but week is
  computed twice and shows a stale value after a week-start change until the rescan lands (here that window shows the
  pending placeholder instead). Its removal order also breaks the build mid-way.
- **Draft config with Apply and Cancel.** Would allow Cancel, but adds a second owner of the `Config` that must stay
  in step with import, reset and presets. Live write was chosen.
- **A preview image in the editor.** Redundant once edits apply live to the menu bar item, and it needed its own
  redraw workaround.
- **AppKit editor.** Predictable in an accessory app and the requirements mention `NSColorWell`, but about a third more
  code in the spike (186 lines against 136) for about 6 MB less memory. Kept as the fallback if a macOS 13 check fails.
- **Synthesized `Codable` for import.** Cannot report every problem with its path, warn on unknown keys, or tell `null`
  from absent.
- **JSON file on disk as the primary store.** Brings back the concerns of the rejected file sync; `UserDefaults` is enough.
- **SwiftUI `ImageRenderer` for the status image.** Bakes in one appearance; the drawing-handler image adapts to the
  menu bar.
- **Per-type editor forms.** One reusable form whose rows hide by traits is much smaller.

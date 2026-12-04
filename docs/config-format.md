# Configuration file format

Read this if you want to write, edit or validate a configuration by hand. Export, import, copy and paste in
**Settings…** all use this one JSON format, and the app stores its configuration as the same text. Why it is shaped this
way: [requirements](specs/menu-bar-customization/requirements.md#configuration-file-json).

Keys are camelCase and enum values are kebab-case. This is the default configuration:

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

## Fields

| Path | Values | Default when omitted |
| --- | --- | --- |
| `version` | `1` | the latest version |
| `settings.budget.monthly`, `.weekly`, `.daily` | dollars from `0.01` to `1000000000`, or `null` for "not set" | unchanged (an absent key leaves the budget as it is) |
| `settings.weekStart` | `"locale"`, or `"monday"` … `"sunday"` | `"locale"` |
| `settings.refreshSeconds` | a number of seconds, at least `10` | `60` |
| `menuBar.elements` | an array of at most 6 elements, drawn left to right | the whole list is replaced when present |

Elements:

| Key | Values | Applies to | Default |
| --- | --- | --- | --- |
| `type` | `usage-text`, `budget-text`, `percent-text`, `remaining-text`, `pie`, `ring`, `bar-horizontal`, `bar-vertical`, `dot` | all | required |
| `scope` | `day`, `week`, `month` | all | required |
| `color` | `{"mode": "standard"}` or `{"mode": "fixed", "value": "auto"}` or `{"mode": "fixed", "value": "#rrggbb"}` | all | `standard` |
| `labelPrefix`, `labelSuffix` | `{"text": "...", "color": "none" \| "element"}` | all | empty text, `none` |
| `centsBelow` | `0` (never), a dollar amount, or `"always"` | `usage-text`, `budget-text`, `remaining-text` | `100` |
| `marker` | `"today"` or `"none"` | `pie`, `ring`, `bar-horizontal`, `bar-vertical` with scope `week` or `month` | `"none"` |

- `standard` color is the blue to orange to red curve for spend against pace; with no budget it falls back to the menu
  bar's own color. `fixed` with `auto` is always the menu bar's color. A hex color has six digits and no alpha; either
  case is accepted and it is stored and exported in lowercase.
- Label text is used exactly as written, spaces included.
- Exported files write every applicable field, with `null` for an unset budget.

## What import does

- **Atomic.** If anything is invalid, nothing is applied and every problem is listed with its JSON path (for example
  `/menuBar/elements/1/scope`).
- **Absent groups stay as they are.** A present `menuBar` replaces the whole element list; a present `settings` takes its
  defaults for an omitted `weekStart` or `refreshSeconds`. Inside `settings.budget`, `null` clears a budget and an absent
  key leaves it.
- **Unknown keys** are ignored with a warning. **A property that does not apply** to its element's type is dropped with a
  warning and not stored. **An unknown `version`** is rejected.
- Import asks for confirmation and offers to export the current configuration first. There is no undo.

Not in the file, because they belong to one machine: the logs folder and launch at login.

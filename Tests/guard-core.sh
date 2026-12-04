#!/usr/bin/env bash
# Guards the Core/App split (see docs/specs/menu-bar-customization/design.md, Boundaries). Usage: guard-core.sh [repo-root]
# Fails (exit 1) and prints every violation; never stops at the first one.
set -uo pipefail
root="${1:-$(dirname "$0")/..}"
cd "$root"
bad=0
fail() { echo "GUARD FAIL: $*"; bad=1; }

# 1. Every Swift file under Sources/ must be directly in Core/ or App/ (a nested file would be compiled by nothing).
while IFS= read -r f; do
    fail "$f is not directly in Sources/Core or Sources/App, so no glob compiles it"
done < <(find Sources -name '*.swift' | grep -vE '^Sources/(Core|App)/[^/]+\.swift$' || true)

# 2. Core imports Foundation and nothing else (allow-list). Each import is judged, so a second bad one is still caught.
for f in Sources/Core/*.swift; do
    [ -e "$f" ] || continue
    # Find import statements, including after `;`, behind attributes, with kind keywords and sub-modules.
    while IFS= read -r module; do
        [ "$module" = "Foundation" ] || fail "$f imports $module"
    done < <(perl -ne '
        while (/(?:^|;)\s*(?:@\w+(?:\([^)]*\))?\s+)*import\s+(?:(?:struct|class|enum|protocol|func|var|let|typealias)\s+)?([A-Za-z_][A-Za-z0-9_]*)/g) { print "$1\n" }
    ' "$f")
    # Conditional imports hide a framework from the check above.
    if grep -nE '#if[[:space:]]+(canImport|os)\(' "$f" >/dev/null; then fail "$f uses a conditional import (#if canImport/os)"; fi
done

# 3. Ambient state (clock, time zone, locale, process, defaults, notifications, file system) only in the named effect files.
# Files allowed to touch ambient state. Adding one weakens this check and needs the maintainer's approval.
effects=(UsageScanner.swift ConfigStore.swift Settings.swift)
for f in Sources/Core/*.swift; do
    [ -e "$f" ] || continue
    name=$(basename "$f")
    skip=0; for e in "${effects[@]}"; do [ "$name" = "$e" ] && skip=1; done
    [ $skip = 1 ] && continue
    # Strip // comments (but not the // of a URL) before looking.
    hits=$(sed -E 's#([^:])//.*$#\1#' "$f" | grep -nE 'Date\(\)|Date\.init|Date\(timeIntervalSinceNow|Date\.now|(TimeZone|Locale|Calendar)\.(current|autoupdatingCurrent)|NSLocale|NSCalendar|ProcessInfo|UserDefaults|NotificationCenter|FileManager|FileHandle|(Data|String|NSData)\(contentsOf|contentsOfFile|UUID\(\)|DispatchTime|getenv|Bundle\.main|NSHomeDirectory' || true)
    [ -n "$hits" ] && fail "$f uses ambient state: $(echo "$hits" | head -3 | tr '\n' ' ')"
done

# 4. Periods is the only place a calendar is built, so every part of the app cuts days, weeks and months the same way.
while IFS= read -r hit; do
    fail "calendar built outside Periods.swift: $hit"
done < <(grep -rnE 'Calendar\(identifier|NSCalendar|Calendar\.current' Sources | grep -v '^Sources/Core/Periods.swift:' || true)

# 5. Only these files may write the configuration (call the store's commit or apply). Adding one needs the maintainer's
# approval; the editor, import and reset code will be named here when it exists.
# SettingsWindow.swift: the budget fields, week start and refresh interval. ConfigActions.swift: import, paste, presets and
# reset (the design's confirmed replacements). WelcomePanel.swift: the first-launch choice.
# ElementEditorModel.swift: the element editor, which writes live.
writers=(Sources/App/SettingsWindow.swift Sources/App/ConfigActions.swift Sources/App/WelcomePanel.swift Sources/App/ElementEditorModel.swift)
while IFS= read -r hit; do
    file=${hit%%:*}
    [ "$(basename "$file")" = ConfigStore.swift ] && continue
    allowed=0; for w in ${writers[@]+"${writers[@]}"}; do [ "$file" = "$w" ] && allowed=1; done
    [ $allowed = 1 ] || fail "$file writes the configuration but is not an allowed writer: $hit"
done < <(grep -rnE '[sS]tore[A-Za-z]*(\.|\?\.)(commit|apply)\(' Sources || true)

exit $bad

#!/usr/bin/env bash
# A check that stops running is a regression too. Compares the checks a test run executed (a log with one message per
# line) with Tests/checks.baseline ("count message" lines) and fails if any baseline check ran fewer times.
# New checks are fine, but are only protected once the baseline records them:
#   Tests/check-floor.sh LOG                  compare (test.sh does this for every run)
#   Tests/check-floor.sh --update LOG         raise the baseline (adds checks, never lowers a count)
#   Tests/check-floor.sh --allow-removal LOG  rewrite it exactly, to drop or rename checks on purpose (needs the
#                                             maintainer's approval)
set -euo pipefail
cd "$(dirname "$0")/.."
baseline=Tests/checks.baseline
mode=compare
case "${1:-}" in --update) mode=update; shift ;; --allow-removal) mode=rewrite; shift ;; esac
log=${1:?usage: check-floor.sh [--update|--allow-removal] LOG}

[ -s "$log" ] || { echo "FLOOR FAIL: $log is missing or empty, so no check ran"; exit 1; }
if [ "$mode" = compare ]; then
    [ -s "$baseline" ] || { echo "FLOOR FAIL: $baseline is missing or empty"; exit 1; }
else
    touch "$baseline"
fi

merge='
FILENAME == basefile { n = $1; sub(/^[0-9]+ /, ""); base[$0] = n; next }
{ cur[$0]++ }
END {
    if (mode == "compare") {
        bad = 0
        for (m in base) if (cur[m] < base[m]) { printf "FLOOR FAIL: \"%s\" ran %d time(s), baseline has %d\n", m, cur[m], base[m]; bad = 1 }
        exit bad
    }
    for (m in cur) { n = cur[m]; if (mode == "update" && (m in base) && base[m] > n) n = base[m]; print n " " m }
    if (mode == "update") for (m in base) if (!(m in cur)) print base[m] " " m
}'

if [ "$mode" = compare ]; then
    awk -v mode=compare -v basefile="$baseline" "$merge" "$baseline" "$log"
else
    awk -v mode="$mode" -v basefile="$baseline" "$merge" "$baseline" "$log" > "$baseline.raw"
    LC_ALL=C sort -k2 "$baseline.raw" > "$baseline.new"
    mv "$baseline.new" "$baseline"; rm -f "$baseline.raw"
    echo "baseline now has $(awk '{s+=$1} END{print s+0}' "$baseline") checks ($(wc -l < "$baseline" | tr -d ' ') distinct)"
fi

#!/usr/bin/env bash
# A check that stops running is a regression too. Compares the checks the test run executed (build/checks.log, one
# message per line) with Tests/checks.baseline ("count message" lines) and fails if any baseline check ran fewer times.
# New checks are fine, but are only protected once the baseline records them:
#   Tests/check-floor.sh --update          raises the baseline (adds checks, never lowers a count)
#   Tests/check-floor.sh --allow-removal   rewrites it exactly, to drop checks on purpose (needs the maintainer's approval)
set -euo pipefail
cd "$(dirname "$0")/.."
log=build/checks.log
baseline=Tests/checks.baseline
mode=${1:-compare}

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

touch "$baseline"
case "$mode" in
    compare) awk -v mode=compare -v basefile="$baseline" "$merge" "$baseline" "$log" ;;
    --update|--allow-removal)
        m=${mode#--}; [ "$m" = "allow-removal" ] && m=rewrite
        awk -v mode="$m" -v basefile="$baseline" "$merge" "$baseline" "$log" | LC_ALL=C sort -k2 > "$baseline.new" && mv "$baseline.new" "$baseline"
        echo "baseline now has $(awk '{s+=$1} END{print s+0}' "$baseline") checks ($(wc -l < "$baseline" | tr -d ' ') distinct)" ;;
    *) echo "usage: $0 [--update|--allow-removal]"; exit 2 ;;
esac

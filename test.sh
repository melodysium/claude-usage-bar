#!/usr/bin/env bash
# Guards the Core/App split, compiles Sources/Core (no AppKit) with the checks in Tests/, runs them in the machine's
# time zone and in two others (UTC+14 and UTC-8 straddle most of the globe), and fails if a check that used to run no
# longer does in any of them. `./test.sh --update-baseline` records new checks (see Tests/check-floor.sh).
set -euo pipefail
cd "$(dirname "$0")"
case "${1:-}" in ""|--update-baseline) ;; *) echo "usage: $0 [--update-baseline]"; exit 2 ;; esac
Tests/guard-core.sh .
mkdir -p build
swiftc -swift-version 5 Sources/Core/*.swift Tests/*.swift -o build/tests

logs=()
run() {   # run NAME [VAR=value ...]
    local name=$1; shift
    local log="$PWD/build/checks-$name.log"
    : > "$log"; logs+=("$log")
    [ "$name" = default ] || echo "time zone ${1#TZ=}:"
    env "$@" CHECK_LOG="$log" build/tests
}
run default
run kiritimati TZ=Pacific/Kiritimati
run los-angeles TZ=America/Los_Angeles

if [ "${1:-}" = --update-baseline ]; then
    Tests/check-floor.sh --update "${logs[0]}"
else
    for log in "${logs[@]}"; do Tests/check-floor.sh "$log"; done
fi

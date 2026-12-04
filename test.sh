#!/usr/bin/env bash
# Guards the Core/App split, compiles Sources/Core (no AppKit) with the checks in Tests/, runs them, and fails if a
# check that used to run no longer does. `./test.sh --update-baseline` records new checks (see Tests/check-floor.sh).
set -euo pipefail
cd "$(dirname "$0")"
Tests/guard-core.sh .
mkdir -p build
swiftc -swift-version 5 Sources/Core/*.swift Tests/*.swift -o build/tests
: > build/checks.log
CHECK_LOG="$PWD/build/checks.log" build/tests
# Day and month boundaries must not depend on the machine's time zone (UTC+14 and UTC-8 straddle most of the globe).
for zone in Pacific/Kiritimati America/Los_Angeles; do
    echo "time zone $zone:"
    TZ=$zone build/tests
done
case "${1:-}" in
    --update-baseline) Tests/check-floor.sh --update ;;
    "") Tests/check-floor.sh ;;
    *) echo "usage: $0 [--update-baseline]"; exit 2 ;;
esac

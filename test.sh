#!/usr/bin/env bash
# Compiles the scanner + pricing with the checks in Tests/main.swift and runs them.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
swiftc -swift-version 5 Sources/Pricing.swift Sources/UsageScanner.swift Sources/HistoryPoints.swift Sources/Budget.swift Sources/Format.swift Sources/EasterEgg.swift Sources/Settings.swift Tests/main.swift -o build/tests
build/tests

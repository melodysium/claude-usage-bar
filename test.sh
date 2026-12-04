#!/usr/bin/env bash
# Guards the Core/App split, then compiles Sources/Core (no AppKit) with the checks in Tests/ and runs them.
set -euo pipefail
cd "$(dirname "$0")"
Tests/guard-core.sh .
mkdir -p build
swiftc -swift-version 5 Sources/Core/*.swift Tests/*.swift -o build/tests
build/tests

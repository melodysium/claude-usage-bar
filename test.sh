#!/usr/bin/env bash
# Compiles Sources/Core (no AppKit) with the checks in Tests/ and runs them.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
swiftc -swift-version 5 Sources/Core/*.swift Tests/*.swift -o build/tests
build/tests

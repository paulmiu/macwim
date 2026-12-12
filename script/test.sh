#!/usr/bin/env bash
set -euo pipefail
cd "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
mkdir -p build
xcrun swiftc -swift-version 6 -strict-concurrency=complete -parse-as-library \
    Sources/Model/*.swift Sources/Services/Storage.swift Tests/ModelTests.swift -o build/ModelTests
./build/ModelTests

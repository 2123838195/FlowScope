#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/cache
swiftc -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path "$PWD/build/cache" -parse-as-library Sources/Shared.swift Sources/Report.swift Sources/Selection.swift Sources/Quota.swift Sources/PlotSeries.swift Tests/ReportTests.swift -o build/report-test
build/report-test

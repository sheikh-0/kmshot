#!/usr/bin/env bash
# Builds and runs the pure-logic tests. Optional arg: path for a sample render PNG.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -o build/kmshot-tests \
  Sources/Config.swift Sources/Geometry.swift Sources/Annotations.swift Tests/main.swift
build/kmshot-tests "$@"

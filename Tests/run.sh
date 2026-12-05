#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc Hotkey.swift Scope.swift ModeSettings.swift GlobalSetup.swift GlobalRelay.swift Tests/main.swift -o "$tmp/test"
"$tmp/test"

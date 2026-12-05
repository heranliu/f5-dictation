#!/bin/sh
set -eu
src=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
out=${1:-"$src/build"}
app="$out/F5 听写.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$src/Info.plist" "$app/Contents/Info.plist"
cp "$src/Resources/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
/usr/bin/xcrun swiftc -O -target "$(uname -m)-apple-macos13.0" \
  "$src/Hotkey.swift" "$src/Scope.swift" "$src/ModeSettings.swift" \
  "$src/GlobalSetup.swift" "$src/GlobalRelay.swift" "$src/main.swift" \
  -o "$app/Contents/MacOS/F5Dictation"
/usr/bin/codesign --force --sign - --options runtime --timestamp=none "$app"
/usr/bin/codesign --verify --strict "$app"
printf '%s\n' "$app"

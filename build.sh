#!/bin/sh
set -eu
src=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
out=${1:-"$src/build"}
mkdir -p "$out"
out=$(CDPATH='' cd -- "$out" && pwd)
cd "$src"
app="$out/F5 听写.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns LICENSE "$app/Contents/Resources/"
executable="$app/Contents/MacOS/F5Dictation"
compile() {
  /usr/bin/xcrun swiftc -O -target "$1-apple-macos13.0" -module-name F5Dictation \
    Hotkey.swift Scope.swift ModeSettings.swift GlobalSetup.swift GlobalRelay.swift main.swift -o "$2"
}
case "${2:-}" in
  --universal)
    scratch=$(mktemp -d)
    trap 'rm -rf "$scratch"' EXIT
    compile arm64 "$scratch/arm64"
    compile x86_64 "$scratch/x86_64"
    /usr/bin/lipo -create "$scratch/arm64" "$scratch/x86_64" -output "$executable"
    ;;
  '') compile "$(uname -m)" "$executable" ;;
  *) echo 'Usage: build.sh [output-directory] [--universal]' >&2; exit 2 ;;
esac
/usr/bin/codesign --force --sign - --options runtime --timestamp=none "$app"
/usr/bin/codesign --verify --strict --all-architectures "$app"
printf '%s\n' "$app"

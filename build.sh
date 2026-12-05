#!/bin/sh
set -eu
src=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
out=${1:-"$src/build"}
identity=${F5_SIGNING_IDENTITY:-}
if [ -n "$identity" ]; then
  case "$identity" in
    *[!0123456789abcdefABCDEF]*)
      echo 'F5_SIGNING_IDENTITY must be the full 40-digit hexadecimal certificate fingerprint.' >&2
      exit 2 ;;
  esac
  if [ "${#identity}" -ne 40 ]; then
    echo 'F5_SIGNING_IDENTITY must be the full 40-digit hexadecimal certificate fingerprint.' >&2
    exit 2
  fi
elif [ -n "${F5_SIGNING_KEYCHAIN:-}" ]; then
  echo 'F5_SIGNING_KEYCHAIN requires F5_SIGNING_IDENTITY.' >&2
  exit 2
fi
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
if [ -n "$identity" ]; then
  bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")
  case "$bundle_id" in
    ''|*[!a-zA-Z0-9.-]*) echo 'Invalid CFBundleIdentifier.' >&2; exit 2 ;;
  esac
  # Pin both the application and the exact signing certificate across updates.
  requirement="identifier \"$bundle_id\" and certificate leaf = H\"$identity\""
  set -- --force --sign "$identity" --requirements "=designated => $requirement" --options runtime --timestamp=none
  if [ -n "${F5_SIGNING_KEYCHAIN:-}" ]; then
    set -- "$@" --keychain "$F5_SIGNING_KEYCHAIN"
  fi
  if ! /usr/bin/codesign "$@" "$app"; then
    echo 'Check that the signing keychain is unlocked and contains the requested certificate and private key.' >&2
    exit 1
  fi
  /usr/bin/codesign --verify --strict --all-architectures --test-requirement "=$requirement" "$app"
else
  /usr/bin/codesign --force --sign - --options runtime --timestamp=none "$app"
  /usr/bin/codesign --verify --strict --all-architectures "$app"
fi
printf '%s\n' "$app"

#!/bin/sh
set -eu
src=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
out=${1:-"$src/build"}
mkdir -p "$out"
out=$(CDPATH='' cd -- "$out" && pwd)
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$src/Info.plist")
filename="F5-Dictation-$version.dmg"

# DiskImages reads the source through a system helper. Give it a private
# temporary folder even when the checkout lives under Desktop or Documents.
scratch=$(mktemp -d)
pending=
trap 'rm -rf "$scratch"; if [ -n "$pending" ]; then rm -f "$pending"; fi' EXIT
folder="$scratch/volume"
"$src/build.sh" "$folder" --universal
ln -s /Applications "$folder/Applications"
# Finder icon view with the app on the left and its drag destination on the right.
cp "$src/packaging/FinderLayout" "$folder/.DS_Store"
/usr/bin/hdiutil create -srcfolder "$folder" -volname "F5 Dictation" \
  -fs HFS+ -format UDZO "$scratch/$filename"
/usr/bin/hdiutil verify "$scratch/$filename"
pending=$(mktemp "$out/.f5-dmg.XXXXXX")
install -m 0644 "$scratch/$filename" "$pending"
mv -f "$pending" "$out/$filename"
printf '%s\n' "$out/$filename"

#!/usr/bin/env bash
# build/Revall.app を組み立てる。署名は、この Mac で動かすためだけのもの (ad hoc)。
set -euo pipefail
cd "$(dirname "$0")/.."

app=build/Revall.app
swift build --configuration release --product Revall
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build --configuration release --show-bin-path)/Revall" "$app/Contents/MacOS/Revall"
cp Resources/Info.plist "$app/Contents/Info.plist"
plutil -lint -s "$app/Contents/Info.plist"
# --options runtime では、entitlements に書かないとマイクを使えない
codesign --force --options runtime --entitlements Resources/Revall.entitlements --sign - "$app"
codesign --verify --strict "$app"
echo "$app"

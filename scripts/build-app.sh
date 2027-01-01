#!/usr/bin/env bash
# build/Revall.app と、その dSYM の build/Revall.dSYM.zip を組み立てる。
#
#   VERSION         Info.plist に書く版。既定の 0.0.0 は「リリースした版ではない」の意味で、更新を確かめない
#   SIGN_IDENTITY   署名に使う証明書。既定の - は、この Mac で動かすためだけの署名 (ad hoc)
set -euo pipefail
cd "$(dirname "$0")/.."

version="${VERSION:-0.0.0}"
identity="${SIGN_IDENTITY:--}"
if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "版の綴りとして読めない: $version (例 0.1.0)" >&2
    exit 1
fi

app=build/Revall.app
swift build --configuration release --product Revall
bin="$(swift build --configuration release --show-bin-path)/Revall"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks"
cp "$bin" "$app/Contents/MacOS/Revall"
# シンボリックリンクを保って写す
sparkle="$app/Contents/Frameworks/Sparkle.framework"
ditto .build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework "$sparkle"
# サンドボックスのアプリだけが使う部品
rm -rf "$sparkle/XPCServices" "$sparkle/Versions/B/XPCServices"
cp Resources/Info.plist "$app/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$version" "$app/Contents/Info.plist"
plutil -lint -s "$app/Contents/Info.plist"

# 公証には Hardened Runtime が要る。手元の組み立てでも有効にして、リリースとの差を減らす
sign=(codesign --force --options runtime --sign "$identity")
# 公証にはタイムスタンプも要るが、ad hoc の署名には付けられない
[[ $identity == - ]] || sign+=(--timestamp)
# 中から順に署名する。--deep は、中の部品にも外側と同じ設定を当てるので使わない
for part in "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle"; do
    "${sign[@]}" "$part"
done

# --options runtime では、entitlements に書かないとマイクを使えない
entitlements=build/Revall.entitlements
cp Resources/Revall.entitlements "$entitlements"
# ad hoc の署名には開発者の印が無く、そのままでは同梱した Sparkle の読み込みを macOS が断る。
# リリースするアプリには付けない
if [[ $identity == - ]]; then
    /usr/libexec/PlistBuddy -c "Add :com.apple.security.cs.disable-library-validation bool true" "$entitlements"
fi
"${sign[@]}" --entitlements "$entitlements" "$app"
codesign --verify --strict --deep "$app"
./scripts/make-dsym.sh "$bin" "$app/Contents/MacOS/Revall" build/Revall.dSYM.zip
echo "$app"

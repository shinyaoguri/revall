#!/usr/bin/env bash
# 組み立てた build/Revall.app が、架空の課題を、タブと別のウィンドウで開いて動き続けるかを確かめる。
#
#   $1  画面の写しを保存する場所 (省くと撮らない)
set -euo pipefail
cd "$(dirname "$0")/.."

swift scripts/make-samples.swift build/samples/情報基礎/レポート
swift scripts/make-samples.swift build/samples/電子工学/レポート 30 --mixed --moodle
swift scripts/make-samples.swift build/samples/電子工学/小課題
samples=$PWD/build/samples
# 前に開いたフォルダと更新の設定を変えずに、見本を開く
build/Revall.app/Contents/MacOS/Revall \
    -openWindows "({folders = (\"$samples/情報基礎/レポート\");},
        {folders = (\"$samples/電子工学/レポート\", \"$samples/電子工学/小課題\");})" \
    -SUEnableAutomaticChecks NO &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
sleep 8
if ! kill -0 "$pid" 2>/dev/null; then
    echo "起動してすぐに終わった" >&2
    exit 1
fi
if [[ -n ${1:-} ]]; then
    mkdir -p "$(dirname "$1")"
    screencapture -x "$1"
fi
echo "起動した"

#!/usr/bin/env bash
# 組み立てた build/Revall.app が架空のレポートを開いて動き続けるかを確かめる。
#
#   $1  画面の写しを保存する場所 (省くと撮らない)
set -euo pipefail
cd "$(dirname "$0")/.."

swift scripts/make-samples.swift build/samples
# 前に開いたフォルダの設定を変えずに、見本を開く
build/Revall.app/Contents/MacOS/Revall -lastFolder "$PWD/build/samples" &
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

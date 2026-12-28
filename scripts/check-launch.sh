#!/usr/bin/env bash
# 組み立てた build/Revall.app が起動し、終わらずに動き続けるかを確かめる。
#
#   $1  画面の写しを保存する場所 (省くと撮らない)
set -euo pipefail
cd "$(dirname "$0")/.."

build/Revall.app/Contents/MacOS/Revall &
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

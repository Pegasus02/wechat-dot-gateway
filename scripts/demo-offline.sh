#!/bin/bash
# Builds a disposable copy, not the installed or running gateway.
set -euo pipefail
umask 077
project="$(cd "$(dirname "$0")/.." && pwd)"
base="${TMPDIR:-/tmp}"
base="${base%/}"
workspace="$(mktemp -d "$base/wechat-dot-offline.XXXXXX")"
screenshots="$(mktemp -d "$base/wechat-dot-preview.XXXXXX")"
trap 'rm -rf "$workspace"' EXIT
mkdir -p "$workspace/source/scripts" "$workspace/preview-state" "$workspace/test-state"
cp -R "$project/mac" "$project/assets" "$workspace/source/"
cp "$project/scripts/build.sh" "$workspace/source/scripts/"
/bin/bash "$workspace/source/scripts/build.sh" >/dev/null
program="$workspace/source/build/微信 Dot 网关.app/Contents/MacOS/ZichaoGatewayPanel"
"$program" --preview "$workspace/preview-state" "$screenshots/panel.png"
"$program" --self-test "$workspace/test-state"
printf '离线预览：%s\n' "$screenshots/panel.png"
printf '未连接微信或 ChatGPT，也未更改正在运行的网关。\n'

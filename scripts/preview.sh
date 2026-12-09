#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build.sh
dir="$(mktemp -d "${TMPDIR:-/tmp}/dot-gateway-preview.XXXXXX")"
trap 'rm -rf "$dir"' EXIT
mkdir -p docs
"build/微信 Dot 网关.app/Contents/MacOS/ZichaoGatewayPanel" --preview "$dir" "$PWD/docs/panel.png"

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build.sh
dir="$(mktemp -d "${TMPDIR:-/tmp}/zichao-test.XXXXXX")"
trap 'rm -rf "$dir"' EXIT
"build/微信 Dot 网关.app/Contents/MacOS/ZichaoGatewayPanel" --self-test "$dir"

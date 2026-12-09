#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build.sh
dir="$(mktemp -d "${TMPDIR:-/tmp}/zichao-test.XXXXXX")"
trap 'rm -rf "$dir"' EXIT
"build/微信 Dot 网关.app/Contents/MacOS/ZichaoGatewayPanel" --self-test "$dir"
xcrun clang -fobjc-arc -Wall -Wextra -Wno-unused-parameter -framework Foundation mac/GatewayCore.m tests/CoreTests.m -o "$dir/core-tests"
"$dir/core-tests" "$dir"
python3 -B tests/test_lifecycle.py "$PWD" "$dir/lifecycle-test"
python3 -B -m unittest discover -s tests -p 'test_receipt_poller.py'

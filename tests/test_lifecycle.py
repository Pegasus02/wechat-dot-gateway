"""Run a fully offline AppKit launch/close/quit scenario with a disposable worker."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

def main(repo, harness):
    with tempfile.TemporaryDirectory(prefix="dot-gateway-fixture-") as temp:
        state = Path(temp)
        worker = state / "fixture.sh"
        marker = state / "pid"
        worker.write_text("""#!/bin/sh
set -eu
umask 077
printf '%s' '{"state":"sent","checkedAt":"2026-01-01T00:00:00Z"}' > "$DOT_GATEWAY_STATE_DIR/.status.tmp"
mv "$DOT_GATEWAY_STATE_DIR/.status.tmp" "$DOT_GATEWAY_STATE_DIR/wechat-daily-result.json"
exec /bin/sleep 20
""")
        worker.chmod(0o700)
        (state / "worker.json").write_text(json.dumps({"executable": "/bin/sh", "arguments": [str(worker)]}))
        subprocess.run(["xcrun", "clang", "-fobjc-arc", "-Wno-deprecated-declarations",
                        "-framework", "AppKit", "-I", str(repo / "mac"),
                        str(repo / "tests/AppLifecycle.m"), str(repo / "mac/GatewayCore.m"),
                        "-o", str(harness)], check=True)
        subprocess.run([str(harness), str(state), str(marker)], check=True, timeout=16)
        try:
            os.kill(int(marker.read_text()), 0)
        except ProcessLookupError:
            pass
        else:
            raise RuntimeError("The fixture worker was still running after Quit")
        print("PASS native launch -> status report -> duplicate lock -> background -> Quit -> worker removed")

if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve())

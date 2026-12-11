#!/usr/bin/env bash
# Sandbox test for upgrade-watch.sh (one-click updates). Uses a fake upgrade.sh.
set -u
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "[PASS] $*"; }
bad() { FAIL=$((FAIL+1)); echo "[FAIL] $*"; }
check() { if eval "$1"; then ok "$2"; else bad "$2"; fi; }

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SB="$(mktemp -d /tmp/watcher_test.XXXXXX)"; trap 'rm -rf "$SB"' EXIT
cp "$ROOT/upgrade-watch.sh" "$SB/"
cd "$SB" && git init -q && git -c user.email=t@t -c user.name=t commit -q --allow-empty -m init

# 1. No request: heartbeat only
./upgrade-watch.sh --once
check '[ -f control/status/watcher.alive ]' "heartbeat written"
check '[ ! -f control/status/upgrade.status ]' "no status without a request"

# 2. Successful run; requested_by sanitized
printf 'echo upgrading; exit 0\n' > upgrade.sh
printf '{"requested_at":"x","requested_by":"ad$(rm -rf /)min@church.org"}' > control/inbox/upgrade.request
./upgrade-watch.sh --once
check '[ ! -e control/inbox/upgrade.request ]' "request consumed"
check 'grep -q "\"state\":\"success\"" control/status/upgrade.status' "success status"
check 'grep -q "\"requested_by\":\"adrm-rfmin@church.org\"" control/status/upgrade.status' "requested_by sanitized"
check 'python3 -c "import json;json.load(open(\"control/status/upgrade.status\"))"' "status is valid JSON"
check 'grep -q upgrading control/status/upgrade.log' "log captured"

# 3. Failing run
printf 'echo boom; exit 3\n' > upgrade.sh
echo '{}' > control/inbox/upgrade.request
./upgrade-watch.sh --once
check 'grep -q "\"state\":\"failed\"" control/status/upgrade.status' "failed status"

# 4. Symlinked request is removed, never followed
echo secret > target; ln -s "$SB/target" control/inbox/upgrade.request
printf 'touch ran; exit 0\n' > upgrade.sh
./upgrade-watch.sh --once
check '[ ! -e control/inbox/upgrade.request ] && [ ! -L control/inbox/upgrade.request ]' "symlink request removed"
check '[ ! -f ran ]' "upgrade not run for symlink"
check '[ "$(cat target)" = secret ]' "symlink target untouched"

# 5. Symlinked status dir: refuse
rm -rf control/status; mkdir elsewhere; ln -s "$SB/elsewhere" control/status
./upgrade-watch.sh --once 2>/dev/null; rc=$?
if [ "$rc" -ne 0 ] && [ -z "$(ls elsewhere)" ]; then ok "refuses symlinked status dir"; else bad "refuses symlinked status dir"; fi

echo; echo "Passed: $PASS  Failed: $FAIL"; [ "$FAIL" -eq 0 ]

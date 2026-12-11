#!/usr/bin/env bash
# =============================================================================
# Grace Treasury: the one-click updater (runs on the server itself, as root)
#
# The "Update now" button in Settings > Updates can't rebuild its own containers, so the app
# leaves a request file in control/inbox. This watcher (installed as the systemd service
# `grace-treasury-updater` by install-updater.sh) notices it, runs ./upgrade.sh, and writes
# progress to control/status for the app to show. It touches control/status/watcher.alive
# every few seconds so the app knows the service is running.
#
# Safety: the app container can write ONLY to control/inbox. Everything this script writes
# goes to control/status, which is owned by root and mounted read-only into the container,
# so a compromised app can't trick this root process into writing anywhere else. Nothing
# from the request file is ever run; it only says who asked.
#
#   ./upgrade-watch.sh           watch forever (what the service does)
#   ./upgrade-watch.sh --once    one pass (for cron, or testing)
# =============================================================================
set -uo pipefail

# Everything is inside one function, so bash has read the whole script before upgrade.sh
# replaces it on disk.
main() {
  local APP_DIR
  APP_DIR="${APP_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
  cd "$APP_DIR" || exit 1

  local CONTROL="$APP_DIR/control"
  local INBOX="$CONTROL/inbox" STATUS_DIR="$CONTROL/status"
  local REQ="$INBOX/upgrade.request"
  local STATUS="$STATUS_DIR/upgrade.status" HEARTBEAT="$STATUS_DIR/watcher.alive" LOG="$STATUS_DIR/upgrade.log"
  local INTERVAL="${WATCH_INTERVAL:-5}"

  iso() { date -u '+%Y-%m-%dT%H:%M:%S+00:00'; }
  json_escape() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr -d '\n\r'; }
  revision() { git -c safe.directory="$APP_DIR" rev-parse --short HEAD 2>/dev/null || echo unknown; }

  prepare() {
    for d in "$CONTROL" "$STATUS_DIR" "$INBOX"; do
      if [ -L "$d" ]; then
        echo "[Grace Treasury updater] $d is a symbolic link; refusing to use it." >&2
        exit 1
      fi
    done
    mkdir -p "$INBOX" "$STATUS_DIR"
    if [ "$(id -u)" -eq 0 ]; then
      # Only root may write where this script writes.
      chown root:root "$CONTROL" "$STATUS_DIR"
      chmod 755 "$CONTROL" "$STATUS_DIR"
    fi
  }
  beat() { iso > "$HEARTBEAT"; }
  write_status() { local tmp="$STATUS.tmp"; cat > "$tmp" && chmod 644 "$tmp" && mv -f "$tmp" "$STATUS"; }

  run_once() {
    if [ -L "$REQ" ]; then rm -f "$REQ"; return 1; fi
    [ -f "$REQ" ] || return 1
    local by before after started
    # Only who asked, as plain text; nothing from this file is ever run.
    by="$(head -c 512 "$REQ" | sed -n 's/.*"requested_by" *: *"\([^"]*\)".*/\1/p' | head -n1 | tr -cd 'A-Za-z0-9@._+-' | cut -c1-100)"
    rm -f "$REQ"
    started="$(iso)"
    before="$(revision)"
    printf '{"state":"running","message":"Updating. Grace Treasury will be unavailable for a minute or two while it restarts.","requested_by":"%s","started_at":"%s","revision_before":"%s"}\n' \
      "$(json_escape "$by")" "$started" "$before" | write_status
    bash "$APP_DIR/upgrade.sh" > "$LOG" 2>&1 &
    local pid=$!
    while kill -0 "$pid" 2>/dev/null; do beat; sleep 3; done
    if wait "$pid"; then
      after="$(revision)"
      printf '{"state":"success","message":"%s","requested_by":"%s","started_at":"%s","finished_at":"%s","revision_before":"%s","revision_after":"%s"}\n' \
        "$([ "$before" = "$after" ] && echo 'Already up to date.' || echo 'Update complete.')" \
        "$(json_escape "$by")" "$started" "$(iso)" "$before" "$after" | write_status
    else
      printf '{"state":"failed","message":"The update did not finish. Nothing was changed if it stopped before the rebuild; see the log below or control/status/upgrade.log on the server.","requested_by":"%s","started_at":"%s","finished_at":"%s","revision_before":"%s"}\n' \
        "$(json_escape "$by")" "$started" "$(iso)" "$before" | write_status
    fi
    chmod 644 "$LOG" 2>/dev/null || true
    return 0
  }

  prepare
  if [ "${1:-}" = "--once" ]; then
    beat
    run_once || true
    exit 0
  fi

  echo "[Grace Treasury updater] watching $INBOX every ${INTERVAL}s"
  while true; do
    beat
    if run_once; then
      # upgrade.sh may have replaced this very script: start again from the new copy.
      exec bash "$APP_DIR/upgrade-watch.sh"
    fi
    sleep "$INTERVAL"
  done
}

main "$@"
exit $?

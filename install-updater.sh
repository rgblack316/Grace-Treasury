#!/usr/bin/env bash
# =============================================================================
# Grace Treasury: install (or repair) the one-click updater service
#
# Sets up upgrade-watch.sh as the systemd service `grace-treasury-updater`, which is what
# the "Update now" button in Settings > Updates talks to. Safe to run any number of times:
#   cd ~/grace-treasury && sudo ./install-updater.sh
# upgrade.sh and install.sh run it for you.
# =============================================================================
set -uo pipefail

INSTALL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE="grace-treasury-updater"
UNIT="/etc/systemd/system/$SERVICE.service"
log() { echo "[Grace Treasury] $*"; }

if ! command -v systemctl >/dev/null 2>&1; then
  log "systemd isn't available. For one-click updates, keep ./upgrade-watch.sh running as root on the server."
  exit 0
fi

chmod +x "$INSTALL_DIR/upgrade.sh" "$INSTALL_DIR/upgrade-watch.sh" "$INSTALL_DIR/install-updater.sh" 2>/dev/null || true

if systemctl is-active --quiet "$SERVICE.service" 2>/dev/null \
   && grep -qF "WorkingDirectory=$INSTALL_DIR" "$UNIT" 2>/dev/null; then
  log "The one-click updater service is running."
  exit 0
fi

SUDO=""
if [ "$(id -u)" -ne 0 ]; then
  SUDO="sudo"
  if ! sudo -n true 2>/dev/null && [ ! -t 0 ]; then
    log "The one-click updater service isn't installed, and this session can't use sudo. Run: sudo ./install-updater.sh"
    exit 0
  fi
fi

log "Installing the one-click updater service ($SERVICE)…"
$SUDO tee "$UNIT" >/dev/null <<UNITEOF
[Unit]
Description=Grace Treasury one-click updater
After=docker.service
Wants=docker.service

[Service]
Type=simple
WorkingDirectory=$INSTALL_DIR
ExecStart=/usr/bin/env bash "$INSTALL_DIR/upgrade-watch.sh"
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
UNITEOF
$SUDO systemctl daemon-reload
if $SUDO systemctl enable "$SERVICE.service" >/dev/null 2>&1 && $SUDO systemctl restart "$SERVICE.service"; then
  log "Done. The Update now button in Settings > Updates now works."
else
  log "Couldn't start the service. Check: sudo systemctl status $SERVICE"
fi
exit 0

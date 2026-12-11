#!/bin/sh
# Start as root only long enough to give the app user its backup folder, then drop privileges.
set -e
BACKUP_DIR="${BACKUP_DIR:-/data/backups}"
mkdir -p "$BACKUP_DIR"
# Own the folder and the app's own backup files (not other things an admin put there, e.g. pre-upgrade dumps).
chown app:app "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"
find "$BACKUP_DIR" -maxdepth 1 -name 'church-treasury-backup-*.json' -exec chown app:app {} + -exec chmod 600 {} + 2>/dev/null || true
# One-click updates: the app may only drop requests into control/inbox. (control/status is
# mounted read-only; the updater service on the server owns it.)
INBOX="${CONTROL_DIR:-/data/control}/inbox"
if [ -d "$INBOX" ] && [ ! -L "$INBOX" ]; then
  chown app:app "$INBOX" && chmod 700 "$INBOX" || true
fi
exec setpriv --reuid=app --regid=app --init-groups "$@"

#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ── Config ────────────────────────────────────────────────────
VW_DATA="${VW_DATA:-$SCRIPT_DIR/vw-data}"
BACKUP_DIR="${VW_BACKUP_DIR:-/backups/vaultwarden}"
RETENTION_DAYS="${VW_RETENTION_DAYS:-7}"
DATE=$(date +%Y%m%d_%H%M%S)

RCLONE_CONFIG="${RCLONE_CONFIG:-/root/.config/rclone/rclone.conf}"
RCLONE_REMOTE="${VW_RCLONE_REMOTE:-gdrive:vaultwarden-backups}"

log() { echo "[vw-backup $(date '+%H:%M:%S')] $*"; }
die() { log "ERROR: $*"; exit 1; }

mkdir -p "$BACKUP_DIR"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

# ── SQLite database (consistent snapshot, WAL-safe) ───────────
log "Snapshotting SQLite database..."
sqlite3 "$VW_DATA/db.sqlite3" ".backup '$STAGE/db.sqlite3'" \
    || die "SQLite .backup failed"

# ── Supporting files & attachments ────────────────────────────
# rsa_key.* signs auth tokens — never skip it. icon_cache/ (regenerable
# favicons) and tmp/ (transient) are intentionally omitted.
log "Collecting config, keys, attachments and sends..."
for item in config.json attachments sends; do
    if [[ -e "$VW_DATA/$item" ]]; then
        cp -a "$VW_DATA/$item" "$STAGE/"
    fi
done

# All rsa_key variants (.pem / .der / .pub.*), whatever this version emits
shopt -s nullglob
rsa_keys=("$VW_DATA"/rsa_key.*)
shopt -u nullglob
(( ${#rsa_keys[@]} )) && cp -a "${rsa_keys[@]}" "$STAGE/" || log "WARN: no rsa_key.* files found"

# ── Archive ───────────────────────────────────────────────────
ARCHIVE="$BACKUP_DIR/vaultwarden_${DATE}.tar.gz"
log "Creating archive..."
tar -czf "$ARCHIVE" -C "$STAGE" . || die "Archive creation failed"
log "Archive done — $(du -sh "$ARCHIVE" | cut -f1)"

# ── Remote offsite sync (rclone → Google Drive) ───────────────
if command -v rclone &>/dev/null && [[ -n "${RCLONE_REMOTE:-}" ]]; then
    log "Syncing to ${RCLONE_REMOTE}..."
    rclone sync "$BACKUP_DIR" "$RCLONE_REMOTE" \
        --config "$RCLONE_CONFIG" \
        --transfers 4 \
        --log-level INFO \
        || die "rclone sync failed"
    log "Remote sync done."
else
    log "rclone/RCLONE_REMOTE not available — skipping offsite sync."
fi

# ── Prune old local backups ───────────────────────────────────
log "Pruning backups older than ${RETENTION_DAYS} days..."
find "$BACKUP_DIR" -name "vaultwarden_*.tar.gz" -mtime "+${RETENTION_DAYS}" -delete

log "All done."

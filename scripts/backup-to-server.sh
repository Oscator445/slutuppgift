#!/usr/bin/env bash
set -Eeuo pipefail

SOURCE_DIR="/srv/company-data/"
DESTINATION="backupserver:/srv/backups/fileserver/"
LOG_DIR="/var/log/backup"
LOG_FILE="$LOG_DIR/backup.log"
LOCK_FILE="/tmp/backup-to-server.lock"

mkdir -p "$LOG_DIR"
touch "$LOG_FILE"

log() {
  printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" | tee -a "$LOG_FILE"
}

# Hindrar två Cron-körningar från att skriva till samma backup samtidigt.
exec 9>"$LOCK_FILE"
if ! flock -n 9; then
  log "HOPPAR ÖVER: en annan säkerhetskopiering körs redan."
  exit 0
fi

log "START: säkerhetskopiering från filserver till backupserver."

# OBS: använd INTE --delete här. Då bevaras säkerhetskopior av filer som
# senare raderas på filservern, vilket gör återställning möjlig.
if rsync --archive --verbose --human-readable --itemize-changes -e ssh \
    "$SOURCE_DIR" "$DESTINATION" >> "$LOG_FILE" 2>&1; then
  log "RESULTAT: LYCKAD säkerhetskopiering."
else
  rsync_status=$?
  log "RESULTAT: MISSLYCKAD säkerhetskopiering (rsync exitkod $rsync_status)."
  exit "$rsync_status"
fi

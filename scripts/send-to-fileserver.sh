#!/usr/bin/env bash
set -Eeuo pipefail

SOURCE_DIR="/home/backup/client-data/"
DESTINATION="fileserver:/srv/company-data/"

if [[ ! -d "$SOURCE_DIR" ]]; then
  echo "Fel: källkatalogen saknas: $SOURCE_DIR" >&2
  exit 1
fi

echo "Skickar klientens filer till filservern ..."
# --delete gör filserverns katalog till en spegling av klientens katalog.
# Det påverkar INTE backupservern; där används ett separat rsync-jobb utan --delete.
rsync --archive --verbose --delete --human-readable -e ssh \
  "$SOURCE_DIR" "$DESTINATION"

echo "Klient -> filserver: överföringen är klar."

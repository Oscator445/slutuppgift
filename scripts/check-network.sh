#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_DIR"

echo "=== Docker Compose-status ==="
docker compose ps

echo
echo "=== IP-adresser ==="
for service in client fileserver backupserver; do
  printf '%-13s ' "$service"
  docker compose exec -T "$service" bash -lc 'hostname -I | awk "{print \$1}"'
done

echo
echo "=== SSH: klient -> filserver ==="
docker compose exec -T -u backup client ssh fileserver 'hostname'

echo
echo "=== SSH: filserver -> backupserver ==="
docker compose exec -T -u backup fileserver ssh backupserver 'hostname'

echo
echo "=== Senaste backup-loggarna ==="
docker compose exec -T -u backup fileserver tail -n 20 /var/log/backup/backup.log

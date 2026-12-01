#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_DIR"

if ! command -v docker >/dev/null 2>&1; then
  echo "Fel: Docker CLI hittades inte. Kontrollera att Codespace har byggts om med .devcontainer/devcontainer.json." >&2
  exit 1
fi

if ! docker compose version >/dev/null 2>&1; then
  echo "Fel: Docker Compose v2 hittades inte. Kontrollera Docker-in-Docker-konfigurationen." >&2
  exit 1
fi

echo "[1/8] Bygger och startar klient, filserver och backupserver ..."
docker compose up -d --build

wait_for_sshd() {
  local service="$1"
  local attempt
  for attempt in $(seq 1 40); do
    if docker compose exec -T "$service" pgrep -x sshd >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  echo "Fel: SSH-servern startade inte i tjänsten $service." >&2
  docker compose logs "$service" || true
  exit 1
}

for service in client fileserver backupserver; do
  wait_for_sshd "$service"
done

echo "[2/8] Skapar kataloger och ger backup-användaren rätt behörigheter ..."
docker compose exec -T -u root client bash -lc \
  'install -d -o backup -g backup -m 0750 /home/backup/client-data; install -d -o backup -g backup -m 0700 /home/backup/.ssh'
docker compose exec -T -u root fileserver bash -lc \
  'install -d -o backup -g backup -m 0750 /srv/company-data /var/log/backup; install -d -o backup -g backup -m 0700 /home/backup/.ssh'
docker compose exec -T -u root backupserver bash -lc \
  'install -d -o backup -g backup -m 0750 /srv/backups/fileserver; install -d -o backup -g backup -m 0700 /home/backup/.ssh'

# En separat nyckel används för varje SSH-sträcka.
echo "[3/8] Skapar SSH-nycklar utan lösenfras ..."
docker compose exec -T -u backup client bash -lc \
  'if [ ! -f /home/backup/.ssh/id_ed25519 ]; then ssh-keygen -q -t ed25519 -N "" -f /home/backup/.ssh/id_ed25519; fi'
docker compose exec -T -u backup fileserver bash -lc \
  'if [ ! -f /home/backup/.ssh/id_ed25519 ]; then ssh-keygen -q -t ed25519 -N "" -f /home/backup/.ssh/id_ed25519; fi'

# Lägg klientens publika nyckel på filservern.
echo "[4/8] Auktoriserar klienten på filservern ..."
docker compose exec -T -u root fileserver bash -lc \
  ': > /home/backup/.ssh/authorized_keys; chown backup:backup /home/backup/.ssh/authorized_keys; chmod 600 /home/backup/.ssh/authorized_keys'
docker compose exec -T client cat /home/backup/.ssh/id_ed25519.pub | \
  docker compose exec -T -u root fileserver bash -lc \
  'cat >> /home/backup/.ssh/authorized_keys; chown backup:backup /home/backup/.ssh/authorized_keys; chmod 600 /home/backup/.ssh/authorized_keys'

# Lägg filserverns publika nyckel på backupservern.
echo "[5/8] Auktoriserar filservern på backupservern ..."
docker compose exec -T -u root backupserver bash -lc \
  ': > /home/backup/.ssh/authorized_keys; chown backup:backup /home/backup/.ssh/authorized_keys; chmod 600 /home/backup/.ssh/authorized_keys'
docker compose exec -T fileserver cat /home/backup/.ssh/id_ed25519.pub | \
  docker compose exec -T -u root backupserver bash -lc \
  'cat >> /home/backup/.ssh/authorized_keys; chown backup:backup /home/backup/.ssh/authorized_keys; chmod 600 /home/backup/.ssh/authorized_keys'

# SSH-alias gör att skripten kan använda värdnamn och rätt nyckel automatiskt.
echo "[6/8] Konfigurerar SSH-alias och Cron ..."
cat <<'SSHCLIENT' | docker compose exec -T -u root client bash -lc 'cat > /home/backup/.ssh/config'
Host fileserver
    HostName 10.123.45.20
    User backup
    IdentityFile /home/backup/.ssh/id_ed25519
    IdentitiesOnly yes
    BatchMode yes
    StrictHostKeyChecking accept-new
SSHCLIENT

docker compose exec -T -u root client bash -lc \
  'chown backup:backup /home/backup/.ssh/config; chmod 600 /home/backup/.ssh/config'

cat <<'SSHSERVER' | docker compose exec -T -u root fileserver bash -lc 'cat > /home/backup/.ssh/config'
Host backupserver
    HostName 10.123.45.30
    User backup
    IdentityFile /home/backup/.ssh/id_ed25519
    IdentitiesOnly yes
    BatchMode yes
    StrictHostKeyChecking accept-new
SSHSERVER

docker compose exec -T -u root fileserver bash -lc \
  'chown backup:backup /home/backup/.ssh/config; chmod 600 /home/backup/.ssh/config'

# Demo: var femte minut. Ändra till "0 2 * * *" för varje natt kl. 02.00.
docker compose exec -T -u root fileserver bash -lc \
  'printf "%s\\n" "*/5 * * * * /usr/local/bin/backup-to-server.sh" | crontab -u backup -'

# Lägg in en exempelrapport om klientens datakatalog är tom.
docker compose exec -T -u backup client bash -lc \
  'if [ ! -f /home/backup/client-data/rapport.txt ]; then printf "Första testfilen i företagets nätverk.\\n" > /home/backup/client-data/rapport.txt; fi'

echo "[7/8] Testar SSH-anslutningarna ..."
docker compose exec -T -u backup client ssh fileserver 'printf "SSH OK: klient -> filserver (%s)\\n" "$(hostname)"'
docker compose exec -T -u backup fileserver ssh backupserver 'printf "SSH OK: filserver -> backupserver (%s)\\n" "$(hostname)"'

echo "[8/8] Genomför första överföringen och första säkerhetskopieringen ..."
docker compose exec -T -u backup client /usr/local/bin/send-to-fileserver.sh
docker compose exec -T -u backup fileserver /usr/local/bin/backup-to-server.sh

echo
echo "Klart! Nätverket är igång."
echo "Klientdator : 10.123.45.10"
echo "Filserver   : 10.123.45.20"
echo "Backupserver: 10.123.45.30"
echo "Cron        : var femte minut på filservern"
echo "Logg        : /var/log/backup/backup.log på filservern"
echo
echo "Visa status med: docker compose ps"

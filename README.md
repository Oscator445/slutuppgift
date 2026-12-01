# Automatiserat backupsystem

Det här projektet bygger ett litet nätverk med tre Linux-containrar: en klientdator, en filserver och en backupserver. Klienten skickar filer till filservern med `rsync` över SSH. Filservern säkerhetskopierar sedan filerna till backupservern. Säkerhetskopieringen körs automatiskt med Cron och resultatet skrivs till en loggfil.

## Innehåll

- [Nätverksöversikt](#nätverksöversikt)
- [Förutsättningar](#förutsättningar)
- [Starta nätverket](#starta-nätverket)
- [Kontrollera nätverket och SSH](#kontrollera-nätverket-och-ssh)
- [Använda nätverket](#använda-nätverket)
- [Testa backupen](#testa-backupen)
- [Testa återställning av en raderad fil](#testa-återställning-av-en-raderad-fil)
- [Kontrollera Cron och loggen](#kontrollera-cron-och-loggen)
- [Stoppa nätverket](#stoppa-nätverket)
- [Viktigt att känna till](#viktigt-att-känna-till)

## Nätverksöversikt

Containrarna är anslutna till Docker-nätverket `backup-lan` och använder fasta IP-adresser.

| Funktion | Docker Compose-tjänst | IP-adress |
|---|---|---|
| Klientdator | `client` | `10.123.45.10` |
| Filserver | `fileserver` | `10.123.45.20` |
| Backupserver | `backupserver` | `10.123.45.30` |

### Sökvägar

| Plats | Sökväg | Innehåll |
|---|---|---|
| Klientdator | `/home/backup/client-data/` | Originalfiler som klienten skickar |
| Filserver | `/srv/company-data/` | Filer som har tagits emot från klienten |
| Backupserver | `/srv/backups/fileserver/` | Säkerhetskopior från filservern |
| Filserver | `/var/log/backup/backup.log` | Logg över säkerhetskopieringar |

### Skript

Skripten finns i projektets `scripts/`-katalog och installeras i containrarna:

- `send-to-fileserver.sh` körs på klientdatorn och skickar klientens filer till filservern.
- `backup-to-server.sh` körs på filservern och säkerhetskopierar filerna till backupservern.
- `bootstrap.sh` förbereder nätverket och SSH-anslutningarna.
- `check-network.sh` kontrollerar nätverkets anslutningar.

## Förutsättningar

- Docker är installerat.
- Docker Compose är tillgängligt med kommandot `docker compose`.
- Projektet är klonat från GitHub eller öppnat i GitHub Codespaces.
- Terminalen är öppen i projektets rotkatalog, där `docker-compose.yml` finns.

## Starta nätverket

1. Bygg avbildningarna och starta containrarna:

   ```bash
   docker compose up -d --build
   ```

2. Kör projektets bootstrap-skript för att förbereda anslutningarna och startinställningarna:

   ```bash
   bash scripts/bootstrap.sh
   ```

3. Kontrollera att containrarna körs:

   ```bash
   docker compose ps
   ```

Om en container inte är igång, kontrollera dess loggar med exempelvis:

```bash
docker compose logs fileserver
```

Byt `fileserver` mot `client` eller `backupserver` för att se loggar från de andra tjänsterna.

## Kontrollera nätverket och SSH

Kör nätverkskontrollen:

```bash
bash scripts/check-network.sh
```

Testa därefter SSH-anslutningarna som användaren `backup`:

```bash
docker compose exec -u backup client ssh -o BatchMode=yes fileserver 'echo SSH CLIENT -> FILESERVER OK'
```

```bash
docker compose exec -u backup fileserver ssh -o BatchMode=yes backupserver 'echo SSH FILESERVER -> BACKUPSERVER OK'
```

Om anslutningarna fungerar visas respektive `OK`-meddelande. SSH-nycklar används så att överföringarna kan göras utan att skriva lösenord manuellt.

## Använda nätverket

### 1. Lägg en fil på klientdatorn

Exempel på hur en testfil skapas i klientens källkatalog:

```bash
docker compose exec -u backup client bash -c 'echo "Min första testfil" > /home/backup/client-data/testfil.txt'
```

### 2. Skicka klientens filer till filservern

Kör överföringsskriptet som användaren `backup`:

```bash
docker compose exec -u backup client /usr/local/bin/send-to-fileserver.sh
```

Kontrollera att filen kom fram:

```bash
docker compose exec fileserver ls -l /srv/company-data/
```

### 3. Säkerhetskopiera filservern till backupservern

Kör backupskriptet på filservern:

```bash
docker compose exec -u backup fileserver /usr/local/bin/backup-to-server.sh
```

Kontrollera innehållet på backupservern:

```bash
docker compose exec backupserver find /srv/backups/fileserver -type f
```

## Testa backupen

Följande tester kan användas för att visa att filöverföring och säkerhetskopiering fungerar.

### Test A – Ny fil

Skapa en ny fil på klienten:

```bash
docker compose exec -u backup client bash -c 'echo "Test av ny fil - backup fungerar" > /home/backup/client-data/ny-testfil.txt'
```

Skicka filerna till filservern och kör sedan backupen:

```bash
docker compose exec -u backup client /usr/local/bin/send-to-fileserver.sh
docker compose exec -u backup fileserver /usr/local/bin/backup-to-server.sh
```

Kontrollera att filen finns på backupservern:

```bash
docker compose exec backupserver ls -l /srv/backups/fileserver/ny-testfil.txt
```

### Test B – Ändrad fil

Lägg till en rad i en befintlig fil på klienten:

```bash
docker compose exec -u backup client bash -c 'echo "Ändringstest" >> /home/backup/client-data/rapport.txt'
```

Kör överföring och backup:

```bash
docker compose exec -u backup client /usr/local/bin/send-to-fileserver.sh
docker compose exec -u backup fileserver /usr/local/bin/backup-to-server.sh
```

Läs filen från backupservern och kontrollera att den nya raden finns med:

```bash
docker compose exec backupserver cat /srv/backups/fileserver/rapport.txt
```

## Testa återställning av en raderad fil

Det här testet visar att en fil som försvinner från klienten fortfarande kan finnas kvar i backupen och återställas.

1. Skapa en särskild testfil på klienten:

   ```bash
   docker compose exec -u backup client bash -c 'echo "Detta är en återställningstestfil" > /home/backup/client-data/restore-test.txt'
   ```

2. Skicka filen till filservern och säkerhetskopiera den:

   ```bash
   docker compose exec -u backup client /usr/local/bin/send-to-fileserver.sh
   docker compose exec -u backup fileserver /usr/local/bin/backup-to-server.sh
   ```

3. Ta bort testfilen från klienten och kör klientöverföringen igen. Då tas filen även bort från filservern eftersom klientöverföringen speglar källkatalogen:

   ```bash
   docker compose exec -u backup client rm /home/backup/client-data/restore-test.txt
   docker compose exec -u backup client /usr/local/bin/send-to-fileserver.sh
   ```

4. Kontrollera att filen fortfarande finns på backupservern:

   ```bash
   docker compose exec backupserver find /srv/backups -name restore-test.txt
   ```

5. Återställ filen från backupservern till filservern:

   ```bash
   docker compose exec -u backup fileserver rsync -av backupserver:/srv/backups/fileserver/restore-test.txt /srv/company-data/
   ```

6. Kontrollera filens innehåll:

   ```bash
   docker compose exec fileserver cat /srv/company-data/restore-test.txt
   ```

   Förväntat innehåll:

   ```text
   Detta är en återställningstestfil
   ```

## Kontrollera Cron och loggen

Backupskriptet är schemalagt att köras var femte minut av användaren `backup` på filservern.

Visa Cron-inställningen:

```bash
docker compose exec -u root fileserver crontab -u backup -l
```

Förväntad rad:

```cron
*/5 * * * * /usr/local/bin/backup-to-server.sh
```

Visa hela loggen:

```bash
docker compose exec fileserver cat /var/log/backup/backup.log
```

Visa bara de senaste raderna:

```bash
docker compose exec fileserver tail -n 30 /var/log/backup/backup.log
```

En lyckad körning avslutas med en rad som innehåller:

```text
RESULTAT: LYCKAD säkerhetskopiering.
```

Om en körning misslyckas står det `MISSLYCKAD` i loggen. Kontrollera då SSH-anslutningen, filrättigheterna och att alla containrar körs.

## Stoppa nätverket

Stoppa containrarna utan att ta bort dem:

```bash
docker compose stop
```

Starta dem igen:

```bash
docker compose start
```

För att visa status:

```bash
docker compose ps
```

## Viktigt att känna till

- Kör överförings- och backupskripten som användaren `backup`, inte som `root`. SSH-nycklarna är konfigurerade för användaren `backup`.
- Klientens överföringsskript använder `rsync --delete`. Filservern speglar därför klientens källkatalog; filer som tas bort från klienten tas också bort från filservern vid nästa överföring.
- Backupskriptet till backupservern använder inte `--delete`. Filer som tas bort från filservern tas därför inte automatiskt bort från backupservern.
- Backupen är inte versionshanterad. En ändrad fil ersätter den tidigare kopian på backupservern. För att kunna återställa flera äldre versioner behöver systemet kompletteras med versionshantering eller tidsstämplade kopior.
- Efter att en fil har återställts till filservern kan nästa klientöverföring ta bort den igen om filen fortfarande saknas på klienten. För en permanent återställning behöver filen även läggas tillbaka i klientens källkatalog eller hanteras så att den inte tas bort av speglingen.
- En backup som bara finns i samma Docker-miljö skyddar inte mot alla typer av fel på värddatorn. En separat kopia på annan fysisk lagring eller annan plats ger bättre skydd.

## Projektfiler

Viktiga filer i projektet:

```text
.
├── .devcontainer/
├── docker/
│   └── start-services.sh
├── scripts/
│   ├── bootstrap.sh
│   ├── check-network.sh
│   ├── send-to-fileserver.sh
│   └── backup-to-server.sh
├── Dockerfile
├── docker-compose.yml
└── README.md
```

---

Projektet är byggt för att demonstrera filöverföring, automatiserad säkerhetskopiering, loggning och återställning med Docker, Linux, SSH, rsync, Bash och Cron.

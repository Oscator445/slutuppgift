# Slutuppgift 3 – Automatiserat backupsystem

Det här projektet bygger ett fungerande övningsnät med tre separata Linux-containrar i GitHub Codespaces:

```text
Klientdator                    Filserver                      Backupserver
10.123.45.10  -- SSH/rsync --> 10.123.45.20 -- rsync via SSH --> 10.123.45.30
                                  |
                                  +-- Bash-script + Cron + loggfil
```

Klienten skickar filer till filservern. Filservern säkerhetskopierar sedan innehållet till backupservern. Alla tre noderna har fasta IP-adresser på ett eget Docker-nätverk.

## 1. Förutsättningar

- Ett GitHub-konto med tillgång till GitHub Codespaces.
- Ett nytt GitHub-repository.
- Codespaces behöver kunna köra Docker-in-Docker. Projektets `.devcontainer/devcontainer.json` aktiverar detta med den officiella Dev Container-funktionen.

## 2. Lägg projektet i GitHub

1. Hämta projektets ZIP-arkiv från där du fick det.
2. Skapa ett nytt repository på GitHub, exempelvis `automatiserat-backupsystem`.
3. Ladda upp ZIP-filen till repositoryt via **Add file → Upload files** och spara ändringen.
4. Öppna **Code → Codespaces → Create codespace on main**.
5. Öppna terminalen i Codespaces.
6. Packa upp projektet i repositoryts rotkatalog. Om ZIP-filen heter `automatiserat-backupsystem.zip`, kör:

   ```bash
   unzip automatiserat-backupsystem.zip -d /tmp/backup-projekt
   cp -a /tmp/backup-projekt/automatiserat-backupsystem/. .
   rm automatiserat-backupsystem.zip
   ```

   Om `unzip` saknas kan du installera det med `sudo apt-get update && sudo apt-get install -y unzip`.

7. Spara filerna i Git:

   ```bash
   git add -A
   git commit -m "Lägg till automatiserat backupsystem"
   git push
   ```

8. Eftersom `.devcontainer/devcontainer.json` nu finns i repositoryts rot ska Codespace byggas om: öppna kommandopaletten med **Ctrl+Shift+P**, välj **Codespaces: Rebuild Container** och vänta tills terminalen har öppnats igen.

9. Kontrollera att Docker fungerar:

   ```bash
   docker --version
   docker compose version
   docker info
   ```

   Om dessa kommandon visar versions-/serverinformation är Docker-miljön redo.

## 3. Starta nätverket

Gör skripten körbara och starta installationen:

```bash
chmod +x scripts/*.sh docker/*.sh
./scripts/bootstrap.sh
```

Skriptet bygger tre containrar, skapar kataloger, skapar två separata SSH-nyckelpar, lägger publika nycklar på rätt servrar, testar SSH, lägger in Cron-jobbet och genomför en första kopiering.

Förväntade fasta adresser:

| Nod | Värdnamn | IP-adress |
|---|---|---|
| Klientdator | `klientdator` | `10.123.45.10` |
| Filserver | `filserver` | `10.123.45.20` |
| Backupserver | `backupserver` | `10.123.45.30` |

## 4. Förstå SSH-nycklarna

Projektet använder två separata nyckelpar:

- Klientens privata nyckel finns i klientcontainern: `/home/backup/.ssh/id_ed25519`. Den publika nyckeln finns i filserverns `authorized_keys`.
- Filserverns privata nyckel finns i filservercontainern: `/home/backup/.ssh/id_ed25519`. Den publika nyckeln finns i backupserverns `authorized_keys`.

Privata nycklar lämnar aldrig sin respektive container. SSH-aliasen `fileserver` och `backupserver` kopplar rätt IP-adress och nyckel till varje anslutning.

Testa anslutningarna separat:

```bash
docker compose exec -u backup client ssh fileserver hostname
docker compose exec -u backup fileserver ssh backupserver hostname
```

Det ska visas `filserver` respektive `backupserver` utan att du behöver ange lösenord.

## 5. Skicka filer från klient till filserver

Klientens arbetskatalog är `/home/backup/client-data/`. Lägg till en testfil:

```bash
docker compose exec -u backup client bash -lc 'echo "Min första säkerhetskopia" > /home/backup/client-data/testfil.txt'
```

Kör klientens Bash-script:

```bash
docker compose exec -u backup client /usr/local/bin/send-to-fileserver.sh
```

Kontrollera att filen finns på filservern:

```bash
docker compose exec -u backup fileserver ls -l /srv/company-data/
docker compose exec -u backup fileserver cat /srv/company-data/testfil.txt
```

## 6. Kör en säkerhetskopiering manuellt

På filservern körs Bash-scriptet som skickar filerna vidare till backupservern:

```bash
docker compose exec -u backup fileserver /usr/local/bin/backup-to-server.sh
```

Kontrollera att kopian finns:

```bash
docker compose exec -u backup backupserver ls -l /srv/backups/fileserver/
docker compose exec -u backup backupserver cat /srv/backups/fileserver/testfil.txt
```

## 7. Testa nya och ändrade filer

### Ny fil

```bash
docker compose exec -u backup client bash -lc 'echo "En helt ny fil" > /home/backup/client-data/nyfil.txt'
docker compose exec -u backup client /usr/local/bin/send-to-fileserver.sh
docker compose exec -u backup fileserver /usr/local/bin/backup-to-server.sh
docker compose exec -u backup backupserver cat /srv/backups/fileserver/nyfil.txt
```

Texten `En helt ny fil` ska visas.

### Ändrad fil

Ändra en fil som redan har säkerhetskopierats:

```bash
docker compose exec -u backup client bash -lc 'echo "Version 2 – filen har ändrats" > /home/backup/client-data/testfil.txt'
docker compose exec -u backup client /usr/local/bin/send-to-fileserver.sh
docker compose exec -u backup fileserver /usr/local/bin/backup-to-server.sh
docker compose exec -u backup backupserver cat /srv/backups/fileserver/testfil.txt
```

Backupservern ska nu visa den nya texten. Den här lösningen uppdaterar den senaste kopian; den sparar inte automatiskt flera historiska versioner av ändrade filer.

## 8. Testa återställning av en borttagen fil

Det här testet visar varför backup-scriptet på filservern **inte** använder rsync-flaggan `--delete`.

1. Kontrollera först att filen finns på backupservern:

   ```bash
   docker compose exec -u backup backupserver ls -l /srv/backups/fileserver/testfil.txt
   ```

2. Ta bort originalet på klienten och spegla borttagningen till filservern:

   ```bash
   docker compose exec -u backup client rm /home/backup/client-data/testfil.txt
   docker compose exec -u backup client /usr/local/bin/send-to-fileserver.sh
   ```

3. Kontrollera att originalet nu saknas på filservern:

   ```bash
   docker compose exec -u backup fileserver ls -l /srv/company-data/testfil.txt
   ```

   Kommandot ska rapportera att filen inte finns.

4. Kontrollera att filen fortfarande finns på backupservern:

   ```bash
   docker compose exec -u backup backupserver ls -l /srv/backups/fileserver/testfil.txt
   ```

5. Återställ filen från backupservern till filservern:

   ```bash
   docker compose exec -u backup fileserver rsync --archive --verbose -e ssh backupserver:/srv/backups/fileserver/testfil.txt /srv/company-data/
   ```

6. Verifiera återställningen:

   ```bash
   docker compose exec -u backup fileserver cat /srv/company-data/testfil.txt
   ```

   Filens innehåll ska visas igen.

## 9. Kontrollera Cron och loggfilen

Bootstrap-skriptet skapar ett Cron-jobb som kör säkerhetskopieringen var femte minut. Det täta intervallet är valt för att du enkelt ska kunna demonstrera funktionen i skolan.

Visa backup-användarens Cron-schema:

```bash
docker compose exec -u backup fileserver crontab -l
```

Förväntad rad:

```cron
*/5 * * * * /usr/local/bin/backup-to-server.sh
```

Visa loggfilen:

```bash
docker compose exec -u backup fileserver cat /var/log/backup/backup.log
```

Varje körning skriver datum, klockslag, start och resultat. Vänta minst fem minuter och kontrollera att en ny körning har lagts till. Du kan även följa loggen:

```bash
docker compose exec -u backup fileserver tail -f /var/log/backup/backup.log
```

Avsluta `tail -f` med **Ctrl+C**.

För ett verkligt produktionsschema kan Cron-raden ändras till `0 2 * * *` för körning varje natt kl. 02.00. För skolans demonstration rekommenderas femminutersintervallet.

## 10. Kontrollkommandon

Visa alla containrar:

```bash
docker compose ps
```

Kontrollera nätverksadresser och SSH:

```bash
./scripts/check-network.sh
```

Visa nätverkets IP-konfiguration:

```bash
docker network inspect backup-lan
```

Visa loggar från en container:

```bash
docker compose logs fileserver
docker compose logs backupserver
```

## 11. Starta om och stänga ned

Starta containrarna igen:

```bash
docker compose start
```

Stoppa containrarna utan att radera data:

```bash
docker compose stop
```

Stäng ned och ta bort containrar/nätverk men behåll de namngivna datavolymerna:

```bash
docker compose down
```

**Viktigt:** `docker compose down -v` raderar även volymerna med klientdata, filserverdata, backupdata och loggar. Använd inte `-v` när du vill behålla dina testresultat.

## 12. Vanliga fel

**`docker: command not found` eller Docker daemon svarar inte**

Kontrollera att `.devcontainer/devcontainer.json` ligger i repositoryts rot och bygg om Codespace via **Codespaces: Rebuild Container**. Kör sedan `docker info` igen.

**SSH frågar efter lösenord eller ger `Permission denied (publickey)`**

Kör om `./scripts/bootstrap.sh`. Kontrollera därefter att nycklarna finns och att behörigheterna är rätt:

```bash
docker compose exec -u backup client ls -la /home/backup/.ssh
docker compose exec -u backup fileserver ls -la /home/backup/.ssh
docker compose exec -u backup backupserver ls -la /home/backup/.ssh
```

**`rsync: command not found`**

Bygg om bilderna och starta om:

```bash
docker compose build --no-cache
docker compose up -d
./scripts/bootstrap.sh
```

**En tidigare SSH-nyckel verkar ha ändrats**

Om du har återskapat en server men behållit klientens kända värdnycklar kan du ta bort den gamla posten och ansluta igen:

```bash
docker compose exec -u backup client ssh-keygen -R 10.123.45.20
docker compose exec -u backup fileserver ssh-keygen -R 10.123.45.30
```

Kör sedan SSH-testen i avsnitt 4.

**Cron kör inte**

Kontrollera att Cron-processen finns och att schemat är installerat:

```bash
docker compose exec fileserver pgrep -a cron
docker compose exec -u backup fileserver crontab -l
```

## 13. Säkerhetsmässiga avgränsningar

Detta är en skol- och demonstrationsmiljö, inte en färdig produktionslösning. Den använder ett internt Docker-nät och publicerar inga SSH-portar mot internet. Lösenordsinloggning via SSH är avstängd och anslutningarna använder nycklar.

Backupservern innehåller den senaste säkerhetskopian av filer som fortfarande finns på filservern samt filer som tidigare funnits där men senare raderats. När en befintlig fil ändras skrivs den tidigare kopian över. För produktionsbruk bör man även planera versionshantering/ögonblicksbilder, offsite-kopia, övervakning av misslyckade jobb och återkommande återläsningstester.

## 14. Koppling till uppgiftens krav

| Krav i uppgiften | Var det visas |
|---|---|
| En eller flera klienter, filserver och backupserver | Tre separata Docker-containrar |
| Fasta IP-adresser | `docker-compose.yml`, nät `10.123.45.0/24` |
| SSH-anslutningar | SSH mellan klient–filserver och filserver–backupserver |
| Säkerhetskopiering med rsync | `scripts/send-to-fileserver.sh` och `scripts/backup-to-server.sh` |
| Eget Bash-script | De två skripten ovan samt `scripts/bootstrap.sh` |
| SSH-nycklar | Skapas och installeras av `scripts/bootstrap.sh` |
| Schemaläggning med Cron | Cron-jobb på filservern, var femte minut |
| Loggfil med genomförd backup | `/var/log/backup/backup.log` på filservern |
| Test av nya och ändrade filer | Avsnitt 7 |
| Återställa borttagna filer | Avsnitt 8 |

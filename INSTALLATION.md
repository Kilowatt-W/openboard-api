# OpenBoard Web mit Docker Compose installieren

Diese Anleitung gilt für **[OpenBoard Web 0.3.1](https://github.com/Kilowatt-W/openboard-api/releases/tag/v0.3.1)** aus dem Community-Projekt Kilowatt-W/openboard-api. Zum Ausprobieren reichen die Webanwendung und ein Browser. Den Desktop-Connector kannst du später hinzufügen.

**Wo soll OpenBoard laufen?**

- [Auf einem Linux-Server, einer VM oder einem Docker-Host mit SSH-Zugang](#linux)
- [Auf deinem Windows-PC mit Docker Desktop](#windows)
- [Erstanmeldung und Funktionstest](#test)
- [Fehler beheben](#hilfe)

Der Server baut sein Image aus dem Quellcode. Verwende **OpenBoard-Web.zip**. Die Pakete mit „Sync“ im Namen gehören auf die Desktop-Rechner. Für die Installation müssen Docker Hub, GitHub, npm, crates.io und die Debian-Paketquellen erreichbar sein. Der erste Build kann mehrere Minuten dauern. Rust, Go und Node.js brauchst du auf dem Host nicht.

> **Bestehende Installation?** Diese Schritte richten eine neue Instanz ein. Vor einem Update das gesamte Datenvolume sichern und den [Abschnitt zu Updates](https://github.com/Kilowatt-W/openboard-api#updates-und-tests) lesen. Für die Vorschau zunächst Testdaten verwenden.

<a id="linux"></a>
## A. Linux-Server mit Docker Compose

### 1. Auf dem Docker-Host anmelden

Öffne eine Shell auf dem Server. Bei SSH ersetzt du `benutzer` und `server` durch deinen Benutzernamen und den Hostnamen oder die IP-Adresse.

```sh
ssh benutzer@server
```

Die folgenden Befehle führst du **auf dem Docker-Host** aus.

```sh
docker info
docker compose version
```

Beide Befehle müssen funktionieren. Falls Docker oder das Compose-Plugin fehlen, folge der [Installationsanleitung von Docker](https://docs.docker.com/compose/install/). Zusätzlich brauchst du Bash, Python 3 mit Standardbibliothek, curl, unzip, sha256sum, sed und openssl.

**Bei Portainer** kannst du dieselben Befehle per SSH auf dem Docker-Host ausführen. Das Projekt verwendet `build: .`. Deshalb braucht Docker das vollständige entpackte Projekt samt Dockerfile. Die Compose-Datei allein im Web-Editor reicht dafür nicht.

### 2. Installationsordner auswählen und Stack starten

Lade das [Installationsskript](https://github.com/Kilowatt-W/openboard-api/blob/main/install.sh) auf den Docker-Host. Starte es als normaler Benutzer mit Docker-Zugriff. Das Skript benötigt Bash und lädt das geprüfte Release selbst herunter.

```sh
curl -fsSL https://raw.githubusercontent.com/Kilowatt-W/openboard-api/main/install.sh -o install-openboard.sh &&
bash install-openboard.sh
```

| Eingabe | Installationsordner |
|---|---|
| Enter oder 1 | `$HOME/openboard-web` im Home-Verzeichnis des angemeldeten Benutzers |
| 2 | `/opt/openboard-web` für eine zentrale Installation auf dem Server |
| 3 | Eigenes vorhandenes Basisverzeichnis, beispielsweise `/srv/docker`. Das Skript ergänzt `openboard-web`. |
| q | Abbrechen |

Bei Auswahl 2 verwendet das Skript bei Bedarf `sudo` nur für den neuen Ordner und dessen Besitzrechte. Ein eigenes Basisverzeichnis muss bereits existieren und beschreibbar sein. Das Skript überschreibt keinen vorhandenen Zielordner. Es prüft außerdem, ob der Compose-Stack oder sein Volume bereits existiert.

### Datenablage auswählen

Nach dem Installationsordner fragt das Skript, wo OpenBoard seine Datenbanken, Konten, Anhänge und Sicherungen unter `/data` speichern soll.

| Eingabe | Datenablage |
|---|---|
| Enter oder 1 | Docker verwaltet das benannte Volume `openboard-web_board`. |
| 2 | Neuer lokaler Ordner. Enter übernimmt `data` unter dem Installationsordner, beispielsweise `/opt/openboard-web/data`. Alternativ einen absoluten Pfad wie `/srv/openboard-daten` eingeben. |
| q | Abbrechen, bevor Dateien angelegt werden. |

Beim lokalen Ordner muss das übergeordnete Verzeichnis bereits vorhanden und beschreibbar sein. Der Datenordner selbst darf noch nicht existieren. Nutze ein lokales Dateisystem auf dem Docker-Host. Lege die laufende SQLite-Datenbank nicht in einem synchronisierten Cloud-Ordner ab.

Der Installer erzeugt für den lokalen Ordner eine `compose.override.yaml`. Sie bindet den Ordner unter `/data` ein. Die Anwendung läuft mit der numerischen Benutzer- und Gruppen-ID des installierenden Benutzers, bei Installation als root mit 10001:10001. Der Ordner erhält Modus 700. Diese Anleitung setzt einen lokalen Docker-Daemon ohne UID-Umsetzung voraus.

Bewahre die Override-Datei bei Updates auf. Normale `docker compose`-Befehle im Installationsordner lesen sie automatisch. Falls du die optionale Git-Einbindung mit expliziten Dateien verwendest, starte die Ordnervariante mit `docker compose -f compose.yaml -f compose.override.yaml -f compose.git.yaml up -d --build --wait`.

Die Wahl gilt für eine Neuinstallation. Ein Wechsel überträgt keine bestehenden Daten. Sichere immer den ganzen Inhalt von `/data` bei gestopptem Container und die `.env` separat. Die täglichen JSON-Dateien befinden sich am selben Speicherort wie die Datenbank.

### Wenn OpenBoard-Ressourcen vorhanden sind

Der Installer zeigt vorhandene Volumes, Container (auch gestoppte) und Netzwerke für den vorgesehenen Projektnamen an. Auch bei lokaler Datenablage kann ein früheres Docker-Volume existieren. Das ist kein Grund, es zu löschen.

- **Du möchtest die bestehenden Daten weiterverwenden?** Enter drücken und die bisherige Installation prüfen. Mit `docker compose ls -a` findest du vorhandene Compose-Projekte. Ein altes Volume kann auch ohne Container Daten enthalten.
- **Du willst eine leere, getrennte Installation?** Mit `j` den vorgeschlagenen freien Namen bestätigen, beispielsweise `openboard-web-2`. Der Name wird in `.env` gespeichert. Die neue Instanz verwendet den gewählten lokalen Ordner oder ein eigenes Volume wie `openboard-web-2_board`. Vorhandene Daten werden weder gelöscht noch übernommen.

### Optionale Bereinigung alter Docker-Ressourcen

Wenn der Installer einen belegten Namen meldet, wähle **b** für die Bereinigung oder **j** für eine getrennte, leere Installation. Enter bricht die Neuinstallation ab. Ohne Installation kannst du den aktuellen Installer auch direkt im Bereinigungsmodus starten. Das funktioniert auch bei noch vorhandenem Installationsordner.

```sh
bash install-openboard.sh --cleanup
```

Standardprojekt ist `openboard-web`. Eine getrennte Instanz gezielt mit ihrem Namen aus der jeweiligen `.env` auswählen, zum Beispiel `bash install-openboard.sh --cleanup openboard-web-2`.

1. Prüfe den angezeigten Projektnamen und die Liste der Ressourcen. Der Installer stoppt keine Dienste selbst. Laufende Instanzen müssen zunächst im richtigen Projektordner mit `docker compose stop` gestoppt werden. Vor dem Löschen das gesamte Verzeichnis `/data` bei gestopptem Container extern sichern und die Sicherung prüfen.
2. Falls gestoppte OpenBoard-Container oder das zugehörige Standardnetzwerk existieren, ist dafür eine genaue Textbestätigung nötig. Für das Standardprojekt lautet sie `BEREINIGEN openboard-web`. Damit entfällt auch die beschreibbare Containerschicht.
3. Das benannte Datenvolume braucht eine **eigene** Bestätigung. Enter erhält es. Nur wenn du alle Daten darin dauerhaft verwerfen willst, gib den angezeigten Text ein, beim Standardprojekt `LOESCHEN openboard-web_board`. Damit gehen auch Konten, Anhänge und Sicherungen auf dem Volume verloren.
4. Eine eigenständige Bereinigung endet danach. Bei der Auswahl **b** im Installer wird der Projektname erneut geprüft. Bei erhaltenem Volume kannst du die getrennte Installation wählen.

Der Installer entfernt keine lokalen Datenordner, Installationsordner, Images oder fremden Stacks und verwendet kein globales Docker-Pruning. Ein vorhandener Installationsordner bleibt für eine Neuinstallation gesperrt. Externe Volumes, fremde Compose-Zuordnungen und aktive Ressourcen werden abgewiesen. Bei Volumes ohne Projektlabel die Herkunft besonders sorgfältig prüfen.

### Bind-Adresse und Port festlegen

Der Installer fragt, ob OpenBoard wirklich nur lokal auf `127.0.0.1` erreichbar sein soll.

| Eingabe | Erreichbarkeit |
|---|---|
| Enter oder 1 | Nur lokal auf `127.0.0.1`. Empfohlen bei SSH-Tunnel oder HTTPS-Reverse-Proxy auf demselben Host. |
| 2 | Eine bestimmte IPv4-Adresse dieses Servers, etwa `192.168.1.50`. Der Installer prüft, ob die Adresse auf dem Host verwendbar ist. |
| 3 | Alle IPv4-Schnittstellen (`0.0.0.0`). Im Browser die tatsächliche IP-Adresse des Servers verwenden. |

Bei einer Freigabe über Loopback hinaus ist eine ausdrückliche Bestätigung nötig. **Der direkte HTTP-Zugriff ist unverschlüsselt.** Er kann je nach Netzwerk auch über das Internet erreichbar sein. Für den Dauerbetrieb HTTPS verwenden. Der Desktop-Connector unterstützt HTTP nur auf dem lokalen Rechner. [Hinweise zur Docker-Portfreigabe](https://docs.docker.com/engine/network/port-publishing/)

Anschließend den TCP-Port eingeben. Enter übernimmt **8090**. Der Installer prüft die Bindung auf dem Docker-Host und die Portfreigaben laufender Container. Bei Belegung bietet er den nächsten Port zur Prüfung an. Mit `q` kannst du abbrechen. Direkt nach dem Build wird der Port erneut geprüft. Erst Docker reserviert den Port beim Start.

Die Auswahl wird als `BIND_ADDRESS` und `PORT` in der lokalen `.env` gespeichert. Nachträgliche Änderungen mit `docker compose up -d --wait` übernehmen. Die interaktive Prüfung gehört zum Linux-Installer. Beim direkten Aufruf von Compose prüft Docker selbst die Bindung.

### Abschlussübersicht

Sobald der Dienst `ok` zurückgibt, zeigt der Installer die passenden Links zu Weboberfläche und Statusprüfung, die Bind-Adresse, den gewählten Port, die Erstanmeldung sowie die tatsächlichen Installations- und Datenpfade. Bei lokaler Bindung enthält die Ausgabe einen SSH-Tunnelbefehl. Ersetze bei Bedarf `SERVER` und den Benutzernamen. Für alle IPv4-Schnittstellen werden mögliche Serveradressen aufgeführt. Die Erreichbarkeit hängt vom jeweiligen Netz und den Firewallregeln ab.

Das Startpasswort wird nicht ausgegeben. Die Übersicht enthält außerdem Verwaltungsbefehle und Links zu Dokumentation, Connector, Downloads und Support.

Für spätere Befehle den angezeigten `cd`-Befehl verwenden, zum Beispiel `cd /opt/openboard-web` bei Auswahl 2. Bei abgebrochenem Build mit vorhandener `.env` direkt im Zielordner `docker compose up -d --build --wait` erneut ausführen.

### 3. Im Browser öffnen

Bei Auswahl 2 oder 3 die Adresse und den Port aus der Ausgabe verwenden. Bei Auswahl 3 für andere Geräte die Server-IP einsetzen. Beispiel für ein Testnetz mit eigener IP und Port 8091 ist `http://192.168.1.50:8091`.

Die folgenden Beispiele gelten für die Standardeinstellung. Ersetze bei einem anderen Port die Portnummern entsprechend.

Wenn du direkt am Docker-Host sitzt, öffne [http://127.0.0.1:8090](http://127.0.0.1:8090).

**Wenn der Server ein anderer Rechner ist**, öffne auf deinem eigenen PC ein zweites Terminal und starte den SSH-Tunnel. Ersetze erneut `benutzer@server`.

```sh
ssh -N -L 127.0.0.1:8090:127.0.0.1:8090 benutzer@server
```

Lass das Fenster geöffnet. Eine leere Anzeige nach der Anmeldung ist normal. Öffne jetzt auf deinem PC [http://127.0.0.1:8090](http://127.0.0.1:8090). Mit Strg+C beendest du nur den Tunnel. Der Container läuft weiter.

Die Standardkonfiguration bindet Port 8090 an die Loopback-Adresse des Hosts. Ein Aufruf über `http://server:8090` von einem anderen Rechner funktioniert deshalb nicht. Für dauerhaften Zugriff mehrerer Geräte einen HTTPS-Reverse-Proxy auf dem Host mit Ziel `http://127.0.0.1:8090` einrichten. Er muss den Authorization-Header weiterreichen. Port 8081 bleibt intern.

Weiter zur [Erstanmeldung](#test).

<a id="windows"></a>
## B. Lokaler Windows-PC

1. [Docker Desktop für Windows installieren](https://docs.docker.com/desktop/setup/install/windows-install/), starten und Linux-Container verwenden.
2. [OpenBoard-Web.zip herunterladen](https://github.com/Kilowatt-W/openboard-api/releases/download/v0.3.1/OpenBoard-Web.zip) und im Downloadordner speichern.
3. PowerShell öffnen. Der folgende Block erwartet die ZIP im Standard-Downloadordner und legt einen neuen Ordner unter deinem Benutzerprofil an.

```powershell
$ErrorActionPreference = 'Stop'
docker info
if ($LASTEXITCODE) { throw 'Docker Desktop starten.' }
docker compose version
if ($LASTEXITCODE) { throw 'Docker Compose fehlt.' }
$zip = Join-Path $HOME 'Downloads\OpenBoard-Web.zip'
$target = Join-Path $HOME 'openboard-web'
if (Test-Path -LiteralPath $target) { throw 'Zielordner existiert bereits.' }
$sums = (Invoke-RestMethod 'https://github.com/Kilowatt-W/openboard-api/releases/download/v0.3.1/SHA256SUMS')
$expected = [regex]::Match([string]$sums, '(?m)^([a-f0-9]{64})  OpenBoard-Web\.zip\r?$').Groups[1].Value
if (!$expected -or (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $expected) { throw 'Prüfsumme stimmt nicht.' }
Expand-Archive -LiteralPath $zip -DestinationPath $target
Set-Location -LiteralPath $target
.\Start-OpenBoard.ps1
```

Falls die Skriptausführung gesperrt ist, kannst du im entpackten Projektordner stattdessen eine Datei namens `.env` mit der Zeile `ADMIN_PASSWORD=...` anlegen. Ersetze die drei Punkte durch 48 zufällige Hex-Zeichen aus einem Passwortmanager. Anschließend `docker compose up -d --build --wait` ausführen. Eine bestehende `.env` nicht überschreiben.

Zum Prüfen in PowerShell ausführen

```powershell
docker compose ps
(Invoke-WebRequest http://127.0.0.1:8090/health).Content
```

Erwartet wird `ok`. Öffne [OpenBoard im Browser](http://127.0.0.1:8090).

<a id="test"></a>
## Erstanmeldung und Funktionstest

1. Öffne die Datei `.env` im Installationsordner lokal mit einem Texteditor. Unter Linux kannst du dafür `nano .env` verwenden. Behandle die Datei vertraulich und lade sie nicht bei GitHub hoch.
2. Melde dich mit **admin** und dem Wert hinter `ADMIN_PASSWORD=` an. Ändere das Passwort unter **Benutzerverwaltung → Eigenes Passwort ändern** und melde dich erneut an. Spätere Änderungen an `.env` setzen das Konto nicht zurück.
3. Lege ein Testprojekt und eine Karte mit einer Notiz an. Verschiebe die Karte in eine andere Spalte.
4. Führe im Installationsordner `docker compose restart openboard` aus. Sobald `docker compose ps` wieder einen gesunden Dienst zeigt, melde dich erneut an. Projekt, Karte und Notiz sollten noch vorhanden sein.
5. Optional den [Desktop-Connector installieren](https://github.com/Kilowatt-W/openboard-api/tree/main/connector). Für den ersten Versuch ein leeres Desktop-Board und ein persönliches Lesetoken verwenden. Der Connector synchronisiert den gesamten Arbeitsbereich.

Die Daten liegen unter `/data` im Container. Unter Windows ist dafür standardmäßig das benannte Docker-Volume eingerichtet. Konten und Anhänge gehören zur vollständigen Sicherung. Den Befehl `docker compose down -v` vermeiden, da er das Volume löscht. [Sicherung und Wiederherstellung](https://github.com/Kilowatt-W/openboard-api#betrieb-und-sicherung)

<a id="hilfe"></a>
## Fehler beheben

### Sicherung wiederherstellen

Ab Web 0.3.1 liegt `restore.sh` neben `compose.yaml`. Eine ältere Installation zuerst mit `bash update.sh` aktualisieren. Für die Wiederherstellung muss die lokale Standardinstallation laufen. Das Skript benötigt Bash, Docker Compose, Python 3, gzip, sha256sum und flock. Plane Platz für eine weitere Sicherung und den entpackten Datenbestand ein.

```bash
cd /opt/openboard-web
bash restore.sh
```

1. Vorher alle Desktop-Connectoren pausieren, damit lokale Änderungen den zurückgespielten Stand nicht gleich wieder überschreiben. Nur eigene vertrauenswürdige Sicherungen verwenden.
2. Unter `backups/` gefundene Sicherungen erscheinen mit UTC-Zeit und Archivgröße, die neueste zuerst. Nummer eingeben oder mit `q` abbrechen.
3. Das Skript prüft Prüfsummen, Archivpfade, beide SQLite-Dateiköpfe und die Compose-Projektzuordnung. Für Auswahl 2 zum Beispiel exakt `RESTORE 2` eingeben.
4. Der Container stoppt. Vor dem Austausch erstellt das Skript eine neue vollständige Sicherung des bisherigen Zustands. Bei einem Fehler dieser Sicherung bricht es ab. Die Daten werden vor dem Austausch im bestehenden Volume oder Datenordner entpackt.
5. Nach erfolgreicher Gesundheitsprüfung mit den damaligen Zugangsdaten anmelden. Projekte, Anhänge, Token und Benutzer prüfen. Alte Tokens können wieder gültig sein. Nicht mehr benötigte Tokens widerrufen und Desktop-Daten vor erneutem Sync abgleichen.

**Umfang** – Das gesamte Verzeichnis `/data` und die Datei `.env` werden ersetzt. Damit gelten auch wieder der damalige Port und die damalige Bindung. Der aktuelle Programmstand, die Compose-Dateien und die Speicherart bleiben erhalten. Die Sicherung ist kein Versions-Downgrade.

Falls der Start scheitert, mit `docker compose ps -a` und `docker compose logs --tail 50 openboard` prüfen, ob beispielsweise der alte Port belegt ist. Gegebenenfalls `.env` korrigieren und `docker compose up -d --wait` ausführen. Für die Rückkehr zum vorherigen Zustand bei laufendem Stack die vor dem Restore erzeugte Sicherung auswählen. Bei ausgefallenem Stack die manuelle Wiederherstellung im folgenden Abschnitt nutzen.

### Updates mit update.sh

[Desktop-App mit der Web-App koppeln](CLIENTS.md)

Nach der Bestätigung sichert der Installer vor dem Ersetzen von Programmdateien automatisch den kompletten Inhalt von `/data` aus dem laufenden Stack. Das funktioniert für Docker-Volumes und lokale Datenordner. Der Container wird für die Kopie gestoppt und anschließend wieder gestartet. Plane eine kurze Unterbrechung und genügend freien Speicher ein.

Jeder Lauf erzeugt ein eigenes privates Verzeichnis unter `backups/<UTC-Zeit>-<Zufall>/` neben `compose.yaml`. Es enthält `data.tar.gz` mit beiden Datenbanken, Anhängen und bisherigen Exporten, die versteckte Datei `.env`, die Compose-Datei samt vorhandener Override-Datei und `SHA256SUMS`. Bei einem Sicherungsfehler bricht das Update ab. Eine Datei mit Endung `.part` ist keine fertige Sicherung.

Im ausgegebenen Sicherungsverzeichnis kannst du mit `sha256sum -c SHA256SUMS` die Dateien prüfen und mit `tar -tzf data.tar.gz` den Inhalt anzeigen. Zur Wiederherstellung das Archiv in einen leeren Ordner entpacken. Es enthält den Unterordner `data/`. Bei gestopptem Stack dessen Inhalt mit passenden Dateirechten in die leere Datenablage zurückspielen und die zugehörige `.env` und Compose-Konfiguration im Installationsordner verwenden.

Die Sicherungen enthalten Zugangsdaten im Klartext und werden nicht automatisch gelöscht. Sichere sie zusätzlich geschützt auf einem anderen Datenträger. Ein lokales Backup schützt nicht vor Ausfall des Hosts.

Der Linux-Installer legt `update.sh` neben `compose.yaml` an. Im laufenden Stack genügt `bash update.sh`. Das Skript lädt den aktuellen Installer von GitHub und startet ihn ausschließlich mit `--update`. Beim Neustart enden bestehende Sitzungen.

Für ältere Installationen und manuell entpackte ZIPs einmalig im tatsächlichen Installationsverzeichnis nachrüsten:

```bash
cd /opt/openboard-web &&
curl -fsSL https://raw.githubusercontent.com/Kilowatt-W/openboard-api/main/update.sh -o update.sh &&
bash update.sh
```

Alternativ im neuen Installer den bereits vorhandenen Installationsordner wählen und den Wechsel zum Update bestätigen.

### Passwortlänge und Update von Preview 1

Ab Version 0.3.0 beträgt die Mindestlänge standardmäßig **10 Zeichen**. Mit einer Zeile in der Datei `.env` kannst du sie auf eine ganze Zahl zwischen 10 und 256 setzen, beispielsweise:

```dotenv
MIN_PASSWORD_LENGTH=10
```

Die Regel gilt für neue Passwörter, inklusive Erstanlage, Änderung und Zurücksetzen. Das Startskript erzeugt weiterhin ein langes zufälliges Passwort. Eine Änderung der Mindestlänge ändert keine gespeicherten Passwörter. Änderungen in `.env` ab Version 0.3.0 mit `docker compose up -d --wait` aktivieren. Wenn du das gespeicherte Passwort von admin bewusst durch den aktuellen Wert aus `.env` ersetzen möchtest, siehe [Passwort zurücksetzen](#das-passwort-aus-env-funktioniert-nicht).

**Bestehende Linux-Installation von Preview 1:** Zuerst eine vollständige externe Sicherung von /data und .env anlegen. Im tatsächlichen Installationsverzeichnis den aktuellen Installer herunterladen und dort starten:

```sh
cd /opt/openboard-web
curl -fsSL https://raw.githubusercontent.com/Kilowatt-W/openboard-api/main/install.sh -o install-openboard.sh &&
bash install-openboard.sh --update
```

Der Updatebefehl prüft die zu ersetzenden Dateien und legt eine Kopie der bisherigen Programmdateien im Installationsordner an. Bei eigenen Anpassungen an diesen Dateien bricht er ab. Die lokale `.env`, der Projektname und `compose.override.yaml` bleiben erhalten. Bei zusätzlichen Compose-Dateien wie dem optionalen Git-Mount die bisherige Compose-Konfiguration manuell weiterverwenden. Der Anwendungscontainer wird neu erstellt, dadurch enden die aktuellen Anmeldungen.

### Das Passwort aus .env funktioniert nicht

`ADMIN_PASSWORD` initialisiert **admin** nur beim allerersten Start mit leerer Kontendatenbank. Danach gilt der in der Datenbank gespeicherte Wert. Änderungen an `.env` und ein Neustart ändern kein bestehendes Konto. Wenn möglich mit dem bisherigen Passwort anmelden und das Passwort über die Benutzerverwaltung ändern. Bei zwölf Fehlversuchen eine Minute warten.

Wenn du als Serveradministrator keinen Zugang mehr hast, öffne auf dem Docker-Host den tatsächlichen Installationsordner. Die folgenden Befehle prüfen das aktive Konto ohne Änderung oder Ausgabe des Passworts.

```sh
cd /opt/openboard-web
curl -fsSL https://raw.githubusercontent.com/Kilowatt-W/openboard-api/main/install.sh -o install-openboard.sh &&
bash install-openboard.sh --check-admin
```

Wenn die Prüfung einen Unterschied meldet und du den Wert aus `.env` übernehmen möchtest, sichere zuerst die Daten. Wähle ein neues zufälliges `ADMIN_PASSWORD` mit mindestens 10 Zeichen bzw. der konfigurierten Mindestlänge. Bei Sonderzeichen wie Dollarzeichen oder Raute in Compose einfache Anführungszeichen um den Wert verwenden. Alternativ ein langes zufälliges Hex-Passwort wählen. Dann im selben Verzeichnis ausführen:

```sh
bash install-openboard.sh --reset-admin
```

Prüfe die angezeigte Instanz. Nur nach Eingabe von `RESET admin` ändert das Werkzeug das Passwort des aktiven Administratorkontos namens admin. Es widerruft dessen persönliche Tokens und startet den Container neu, wodurch alle Sitzungen enden. Bei identischem Passwort bleibt alles unverändert. Projekte, Anhänge und andere Konten bleiben erhalten. Für eine Passwortänderung niemals das Volume löschen.

| Beobachtung | Nächster Schritt |
|---|---|
| Docker ist nicht erreichbar | Docker Desktop bzw. den Docker-Dienst starten. Mit `docker info` die Verbindung prüfen. |
| Prüfsumme falsch | Abbrechen und die ZIP des verlinkten Releases erneut laden. Die Prüfsumme gilt nur für das Asset OpenBoard-Web.zip dieser Version. |
| Port 8090 belegt | Beim Linux-Installer einen anderen Port wählen. Bei einer bestehenden Installation in `.env` den Eintrag `PORT` auf `8091` setzen oder ergänzen. Danach `docker compose up -d --build --wait` ausführen und die Browseradresse sowie gegebenenfalls den SSH-Tunnel anpassen. |
| Build unterbrochen | Im entpackten Projektordner mit vorhandener `.env` erneut `docker compose up -d --build --wait` ausführen. |
| Container startet nicht | Im Installationsordner `docker compose ps -a` und `docker compose logs --tail 100 openboard` ausführen. Vor dem Teilen von Logs Zugangsdaten entfernen. |
| Server meldet ok, Browser bleibt leer | Prüfen, ob der SSH-Tunnel auf dem eigenen PC läuft und die Adresse 127.0.0.1 samt richtigem Port verwendet wird. |

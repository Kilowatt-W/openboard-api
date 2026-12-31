# OpenBoard Web mit Docker Compose installieren

Diese Anleitung gilt für **[OpenBoard Web 0.1.0 Preview 1](https://github.com/Kilowatt-W/openboard-api/releases/tag/v0.1.0-preview.1)** aus dem Community-Projekt Kilowatt-W/openboard-api. Zum Ausprobieren reichen die Webanwendung und ein Browser. Den Desktop-Connector kannst du später hinzufügen.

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

Beide Befehle müssen funktionieren. Falls Docker oder das Compose-Plugin fehlen, folge der [Installationsanleitung von Docker](https://docs.docker.com/compose/install/). Zusätzlich brauchst du curl, unzip, sha256sum und openssl.

**Bei Portainer** kannst du dieselben Befehle per SSH auf dem Docker-Host ausführen. Das Projekt verwendet `build: .`. Deshalb braucht Docker das vollständige entpackte Projekt samt Dockerfile. Die Compose-Datei allein im Web-Editor reicht dafür nicht.

### 2. Release laden, prüfen und starten

Diesen Block zusammen kopieren. Er legt eine neue Installation unter `~/openboard-web` an und bricht ab, falls der Ordner schon existiert. Das Passwort wird nur in der lokalen Datei `.env` gespeichert.

```sh
(
  set -eu
  umask 077
  mkdir "$HOME/openboard-web"
  cd "$HOME/openboard-web"
  curl -fL -o OpenBoard-Web.zip https://github.com/Kilowatt-W/openboard-api/releases/download/v0.1.0-preview.1/OpenBoard-Web.zip
  echo '9d3e515c742b5ba0172fa1a2ca81cd2a34ae6e93e2842f1da9a81054f2c202d1  OpenBoard-Web.zip' | sha256sum -c -
  unzip -q OpenBoard-Web.zip
  secret=$(openssl rand -hex 24)
  printf 'ADMIN_PASSWORD=%s\n' "$secret" > .env
  docker compose config --quiet
  docker compose up -d --build --wait
  docker compose ps
  curl -fsS http://127.0.0.1:8090/health
)
```

Bei erfolgreichem Start zeigt der letzte Befehl `ok`. Wechsle für spätere Befehle in den Projektordner.

```sh
cd "$HOME/openboard-web"
```

### 3. Im Browser öffnen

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
2. [OpenBoard-Web.zip herunterladen](https://github.com/Kilowatt-W/openboard-api/releases/download/v0.1.0-preview.1/OpenBoard-Web.zip) und im Downloadordner speichern.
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
if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne '9d3e515c742b5ba0172fa1a2ca81cd2a34ae6e93e2842f1da9a81054f2c202d1') { throw 'Prüfsumme stimmt nicht.' }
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

Die Daten liegen im Docker-Volume `board` unter `/data`. Konten und Anhänge gehören zur vollständigen Sicherung. Den Befehl `docker compose down -v` vermeiden, da er das Volume löscht. [Sicherung und Wiederherstellung](https://github.com/Kilowatt-W/openboard-api#betrieb-und-sicherung)

<a id="hilfe"></a>
## Fehler beheben

| Beobachtung | Nächster Schritt |
|---|---|
| Docker ist nicht erreichbar | Docker Desktop bzw. den Docker-Dienst starten. Mit `docker info` die Verbindung prüfen. |
| Prüfsumme falsch | Abbrechen und die ZIP des verlinkten Releases erneut laden. Die Prüfsumme gilt nur für das Asset OpenBoard-Web.zip dieser Version. |
| Port 8090 belegt | In `.env` eine zusätzliche Zeile `PORT=8091` eintragen. Danach `docker compose up -d --build --wait` ausführen und die Browseradresse sowie gegebenenfalls den SSH-Tunnel anpassen. |
| Build unterbrochen | Im entpackten Projektordner mit vorhandener `.env` erneut `docker compose up -d --build --wait` ausführen. |
| Container startet nicht | Im Installationsordner `docker compose ps -a` und `docker compose logs --tail 100 openboard` ausführen. Vor dem Teilen von Logs Zugangsdaten entfernen. |
| Server meldet ok, Browser bleibt leer | Prüfen, ob der SSH-Tunnel auf dem eigenen PC läuft und die Adresse 127.0.0.1 samt richtigem Port verwendet wird. |

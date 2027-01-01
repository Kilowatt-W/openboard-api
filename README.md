# OpenBoard Web

> **[Schritt für Schritt installieren – Linux, Windows und Zugriff per SSH](https://github.com/Kilowatt-W/openboard-api/blob/main/INSTALLATION.md)**

Deutsche Weboberfläche mit React, Node.js 24 für Konten und Zugriffsrechte sowie Axum für den unveränderten [Rust-Kern](https://github.com/igorsyrbu/openboard). Eigenständiges Projekt. Die MIT-Lizenz des Kerns liegt im Image unter /app/LICENSE.openboard.

**Testversion 0.3.1** · [Pakete und Checksummen](https://github.com/Kilowatt-W/openboard-api/releases/tag/v0.3.1) · [Connector-Anleitung](connector/README.md) · [Testläufe](https://github.com/Kilowatt-W/openboard-api/actions)

## Desktop-Clients synchronisieren

**[Windows, macOS oder Linux Schritt für Schritt koppeln](CLIENTS.md)** · [Update mit automatischer Sicherung](INSTALLATION.md#updates-mit-updatesh)

Der optionale OpenBoard Web Sync Connector für Windows, macOS und Linux synchronisiert den **gesamten Arbeitsbereich**. Er verbindet die lokalen Datenbanken der Original-Clients mit diesem Server. Die Clients behalten lokale Kopien, auch bei späterer Sperrung. Nicht für voneinander getrennte Mandanten einsetzen.

1. Vollständige Sicherungen beider Seiten erstellen und zuerst mit Testdaten arbeiten. Leere, unabhängig erstellte Client-Datenbanken verwenden. Keine Kopien derselben SQLite-Datei verbinden.
2. In der Weboberfläche unter „Mein Konto“ bzw. „Benutzerverwaltung“ den Abschnitt „Persönliche API-Tokens · Web Sync“ öffnen. Für jedes Gerät einen Token mit 7, 30, 90 oder 365 Tagen Gültigkeit anlegen und sofort kopieren. Der Server speichert nur den Hash. Ein Passwort- oder Rollenwechsel sperrt auch vorhandene Tokens. Über „Widerrufen“ lässt sich ein einzelnes Gerät trennen.
3. Das passende ZIP herunterladen und entpacken. Windows, Linux oder darwin (macOS) und amd64 (x64) oder arm64 wählen. In OpenBoard den Ordner web-sync über Einstellungen → Connectors hinzufügen. Alternativ `openboard connector add /pfad/zu/web-sync --yes`. Die Binärdateien sind nicht vom Herausgeber signiert oder notarisiert.
4. HTTPS-Adresse des eigenen Servers und persönlichen Token als Secret eintragen. HTTP ist nur am lokalen Rechner erlaubt. „download“ lädt die Serverdaten lokal, „both“ überträgt zusätzlich lokale Daten und Löschungen. Mit Validate prüfen und erst dann aktivieren. Der Zeitplan läuft jede Minute bei geöffneter App. Auch `openboard connector run web-sync` ist möglich.
5. Lesekonten laden nur herunter. Bearbeiter übertragen Aufgaben, deren Reihenfolge, Zeitbuchungen, Links, Pins und Anhänge in vorhandenen Projekten. Projektstruktur zuerst am Server anlegen. Nur Administration darf auch Projektdefinitionen synchronisieren. Ausgeschlossene Änderungen werden gezählt und übersprungen.

Bei Konflikten entscheidet die native OpenBoard-Uhr pro Feld. Ältere Änderungen bleiben soweit vom Kern unterstützt im Verlauf. Verweigerte Änderungen stoppen den betroffenen Lauf ohne Fortschreiben des zugehörigen Positionszeigers. Bereits angenommene Einträge bleiben erhalten. Bei einem neuen Versuch erkennt der Kern bekannte Änderungs-IDs. Bei Konflikten History und Connector-Log prüfen. Geräteuhren aktuell halten.

Anhangsdateien sind optional, 1 Byte bis 10 MiB. Abgleich per Aufgaben-ID, Dateiname und SHA-256. Gleichnamige unterschiedliche Inhalte bleiben erhalten. Identische Kopien werden zusammengefasst. Löschweitergabe für bereits abgeglichene Anhänge ist standardmäßig aus. Ohne diese Einstellung können einseitig gelöschte Dateien wieder erscheinen. Fehlende lokale Dateien aus der Sicherung wiederherstellen. Vor Wechsel der Richtung oder des Servers Daten prüfen und den Connector zurücksetzen.

Für eigene API-Clients gilt POST /api/ mit JSON und Authorization Bearer. Persönliche Tokens dürfen keine Konten oder Tokens verwalten. Die Endpunkte sync_info, sync_base, sync_pull, sync_push und sync_files sind unter sync.mjs beschrieben. Die API arbeitet auf gemeinsamen Daten. Erst nach Tests mit einer Kopie produktiver Daten einsetzen.

## Installation und Umstieg

Docker mit Compose v2 und Linux-Containern verwenden. Der Build benötigt GitHub, npm, crates.io, Docker Hub und Debian-Paketquellen. Auf dem Host ist kein Rust oder Node nötig.

**Beim Umstieg zuerst das vollständige Volume sichern.** In einer bestehenden .env ein neues ADMIN_PASSWORD mit 10 bis 256 Zeichen ergänzen. Das alte gemeinsame BOARD_PASSWORD wird für die Anmeldung nicht akzeptiert. Keinesfalls das frühere geteilte Passwort als Adminpasswort übernehmen. Dasselbe Compose-Projekt und dasselbe Volume weiterverwenden.

Unter Windows in PowerShell im Projektordner starten

```powershell
.\Start-OpenBoard.ps1
```

Unter Linux bei einer Neuinstallation [den Installationsordner auswählen](https://github.com/Kilowatt-W/openboard-api/blob/main/INSTALLATION.md#linux). Enter wählt `~/openboard-web`, Option 2 wählt `/opt/openboard-web` und Option 3 ein eigenes Basisverzeichnis. Anschließend wählst du ein Docker-Volume (Standard) oder einen lokalen Datenordner. Bei einem lokalen Ordner übernimmt Enter den Unterordner `data`. Bewahre die erzeugte `compose.override.yaml` bei Updates auf. Danach wählst du Loopback (Standard), eine bestimmte IPv4-Adresse oder alle IPv4-Schnittstellen. Der Linux-Installer benötigt Python 3 und prüft den TCP-Port vor dem Download und nach dem Build. Bei Belegung kannst du einen anderen Port wählen.

```sh
curl -fsSL https://raw.githubusercontent.com/Kilowatt-W/openboard-api/main/install.sh -o install-openboard.sh &&
bash install-openboard.sh
```

Die Mindestlänge für neue Passwörter ist über `MIN_PASSWORD_LENGTH=10` in .env konfigurierbar (10 bis 256). Die Anmeldung mit bereits gespeicherten Passwörtern bleibt unabhängig davon möglich. [Update und Passwortwiederherstellung](https://github.com/Kilowatt-W/openboard-api/blob/main/INSTALLATION.md#passwortlänge-und-update-von-preview-1)

Das Skript erzeugt .env nur, wenn die Datei fehlt. [OpenBoard öffnen](http://localhost:8090) und bei der ersten Anmeldung **admin** und das zufällige ADMIN_PASSWORD aus .env verwenden. Unter Benutzerverwaltung das eigene Passwort ändern. ADMIN_PASSWORD wird nur bei leerer Kontendatenbank verwendet. Änderungen an .env setzen kein bestehendes Konto zurück. Einen zweiten Admin als Ausfallschutz einrichten. Für den Hostport PORT in .env ändern. Das aktuelle Compose-Setup unterstützt auch BIND_ADDRESS (Standard 127.0.0.1). Das Compose-Image wird als `openboard-web:0.3.1` lokal gebaut. Der Footer verlinkt dieses Webprojekt und das unabhängige Originalprojekt.

Für Zugriff von außen einen SSH-Tunnel wie `ssh -L 8090:127.0.0.1:8090 benutzer@server` oder einen HTTPS-Reverse-Proxy auf dem Host mit Weiterleitung des Authorization-Headers einsetzen. Port 8081 ist nur innerhalb des Containers für den Rust-Dienst bestimmt. Niemals separat freigeben. Eine Instanz pro Volume verwenden.

Alte Docker-Ressourcen lassen sich mit `bash install-openboard.sh --cleanup` prüfen. Gestoppte Container und das Datenvolume werden separat bestätigt. Enter behält das Volume. [Anleitung zur Bereinigung und Datensicherung](https://github.com/Kilowatt-W/openboard-api/blob/main/INSTALLATION.md#optionale-bereinigung-alter-docker-ressourcen)

## Konten und Rollen

Alle Konten sehen alle Projekte einschließlich Archiv und Anhängen. Es gibt keine projektspezifische Isolation. Keine öffentliche Registrierung.

| Funktion | Lesen | Bearbeitung | Administration |
|---|---|---|---|
| Anzeigen, Suchen, Verlauf und Downloads | ja | ja | ja |
| Eigenes Passwort ändern | ja | ja | ja |
| Aufgaben erstellen, ändern, löschen, Zeit buchen, Dateien verwalten, Textimport | – | ja | ja |
| Projekte, Spalten, Module, Labels, Zyklen, Git konfigurieren | – | – | ja |
| JSON-Export und -Import, Konten verwalten | – | – | ja |

In der Seitenleiste unter Benutzerverwaltung Konten erstellen, Rollen ändern, sperren, reaktivieren oder ein Passwort ersetzen. Das eigene Konto lässt sich dort weder sperren noch herabstufen. Passwörter werden mit scrypt und individuellem Salt gespeichert. Acht Stunden gültige zufällige Sitzungstoken stehen im sessionStorage. Abmeldung, Neustart und Änderung eines Kontos beenden die betreffenden Sitzungen. Nach zwölf fehlgeschlagenen Passwortprüfungen innerhalb einer Minute gilt eine gemeinsame Anmeldesperre bis zum Ablauf des Zeitfensters. Nur für vertrauenswürdige Nutzer hinter einer geschützten Netzwerkgrenze einsetzen.

## Bedienung

N legt eine Aufgabe an, / fokussiert die Suche, Strg+K durchsucht alle Projekte. Escape verwirft den Dialog. Karten per Drag-and-drop oder im Editor verschieben. Nach dem ersten Speichern erneut öffnen, um Anhänge, Verknüpfungen, Zeit, Pins und Verlauf zu nutzen. Diese Aktionen wirken sofort. Vor dem Wechsel zu einer Unteraufgabe Änderungen speichern. Bearbeitungen bestehen teilweise aus mehreren Aufrufen. Nach einem Fehler den Stand prüfen.

Andere Sitzungen werden im sichtbaren Board alle 15 Sekunden auf Änderungen geprüft. Dialoge und Einstellungen pausieren die automatische Aktualisierung. Kein gemeinsames Live-Tippen. Gleichzeitige Änderungen am selben Feld können sich überschreiben.

Textimport liest eine ausgewählte UTF-8-Datei mit einer Aufgabe pro Zeile, maximal 100 Zeilen und 64 KiB. Der Import kann bei einem Fehler teilweise abgeschlossen sein. Beim JSON-Import werden übereinstimmende IDs überschrieben. Maximal 32 MiB einschließlich JSON-Kodierung. Dateianhänge bis 10 MiB pro Datei. Nur vertrauenswürdige Downloads öffnen.

## Git und MCP

Optional in .env BOARD_REPOS auf den absoluten Pfad eines Ordners mit vertrauenswürdigen Git-Arbeitskopien setzen. Beim Docker-Volume mit `docker compose -f compose.yaml -f compose.git.yaml up -d --build --wait` starten. Beim lokalen Datenordner zusätzlich die Speicherdatei angeben, also `docker compose -f compose.yaml -f compose.override.yaml -f compose.git.yaml up -d --build --wait`. Unter Einstellungen den direkten Unterordner angeben. Der Containerbenutzer 10001 muss das Repository lesen dürfen und Git muss den Eigentümer akzeptieren. Nur benötigte Repositories einbinden. Commit-ID im Aufgabeneditor hinterlegen. Die Prüfung erfolgt lokal über den Kern. Keine Pushs.

Der lokale MCP-Adapter läuft über stdio mit `node /absoluter/pfad/mcp.mjs` unter Node 24. OPENBOARD_USER und OPENBOARD_PASSWORD über die geschützte Umgebung des Clients für ein eigenes Lesekonto setzen. OPENBOARD_URL ist standardmäßig http://127.0.0.1:8090, für entfernte Ziele HTTPS verwenden. Der Adapter bietet Projekte, Aufgaben, Spalten, Suche und Verlauf an. OPENBOARD_WRITE=1 schaltet zusätzlich das Erstellen von Aufgaben frei, sofern das Konto schreiben darf. Keine Passwörter in Versionsverwaltung oder Chat eintragen. Grundlage ist die [MCP-Spezifikation](https://modelcontextprotocol.io/specification/2025-06-18/basic/lifecycle).

## Betrieb und Sicherung

[Vorhandenes Backup mit `bash restore.sh` auswählen und wiederherstellen](INSTALLATION.md#sicherung-wiederherstellen)

SQLite liegt im Container unter /data/OpenBoard.sqlite. Je nach Installationsauswahl entspricht /data dem Docker-Volume oder dem gewählten lokalen Ordner. Konten liegen in /data/accounts.sqlite und Dateien unter /data/attachments. Der tägliche JSON-Export nach /data/backups wird beim Start und dann stündlich geprüft und für bis zu 30 Tage aufbewahrt. Er enthält weder Konten noch Anhangsdateien. Ein vollständiges Backup erfordert das ganze Volume. Beispiel für eine lokale Kopie mit neuem Zielordner bei gestopptem Container

```sh
docker compose stop
docker compose cp openboard:/data ./Sicherung-neu
docker compose start
docker compose ps
docker compose logs --tail 100 openboard
```

Kopien extern schützen. .env separat sichern. Wiederherstellung zuerst isoliert testen. Kein down -v bei benötigten Daten.

## Versionshinweis für die Administration

Beim Öffnen des Arbeitsbereichs prüft der Server für Administratoren den Hauptzweig main und das jüngste veröffentlichte Release von igorsyrbu/openboard. Bei geöffneter Seite fragt die Oberfläche stündlich nach. Der Server speichert die Antwort sechs Stunden im Arbeitsspeicher. „Jetzt prüfen“ umgeht diesen Cache nach mindestens einer Minute. GitHub erhält nur öffentliche Versionsabfragen, keine Projektinhalte oder Kontendaten. Bei Ausfall bleibt das Board nutzbar.

Die Anzeige verlinkt den Vergleich mit dem tatsächlich gebauten Commit sowie die Release-Notizen. Auch Änderungen an Desktop-Oberflächen und Dokumentation zählen. Das Board installiert nichts automatisch. Der jetzige Build verwendet 24ebdf1b2404a9060c32a4192339c80c792fae20, 33 Commits nach v0.3.0. Bei der Übernahme eines neuen Releases zusätzlich OPENBOARD_RELEASE im Dockerfile auf dessen geprüften Tag setzen. Nach dem Neubau zeigen bereits offene Tabs die neue Version nach erneuter Anmeldung.

## Updates und Tests

Die Webanwendung hat ein eigenes Git-Verzeichnis. Das Original wird beim Build nach Commit-ID geholt. Niemals den Desktop-Hauptzweig in dieses Arbeitsverzeichnis mergen.

- `node --use-system-ca check-upstream.mjs` vergleicht den Pin und den GitHub-Hauptzweig und prüft die Namen der verwendeten Methoden. Das ist kein Nachweis der Kompatibilität der Parameter oder Datenmigrationen.
- Nach Prüfung der verlinkten Änderungen baut `node --use-system-ca check-upstream.mjs --test` nur ein Kandidatenimage. Es ersetzt keine laufende Installation. Voraussetzung ist Docker.
- Für den Probelauf das Image in einem getrennten Container mit eigener Portbindung und einer Kopie des Volumes prüfen. Anmeldung, Rollensperren, Karten, Anhänge, Git, Export, Reimport und Neustart kontrollieren. Erst dann ARG CORE_REV im Dockerfile auf die getestete vollständige SHA ändern, extern sichern und neu bauen. Bei Datenmigrationen für einen Rollback auch das vorherige Volume wiederherstellen.
- `node --test auth.test.mjs` prüft die echte Konten- und MCP-Schicht mit simuliertem Kern. Das Image baut zusätzlich den Rust-Test mit zwei temporären Datenbanken. GET /health prüft die Erreichbarkeit des Kerndienstes.
- Lokaler UI-Test mit Node 24, npm und Edge im Projektordner

```sh
npm install --prefix .test-ui --no-save playwright react@19.1.1 react-dom@19.1.1 esbuild@0.25.9
node -e "require('./.test-ui/node_modules/esbuild').buildSync({entryPoints:['app.jsx'],bundle:true,minify:true,outfile:'.test-ui/app.js',nodePaths:[require('path').resolve('.test-ui/node_modules')]})"
node ui.test.cjs
```

Die HTTP-Schnittstelle erwartet POST /api/login mit JSON-Feldern name und password. Für weitere POST-Aufrufe Authorization Bearer mit ok.token senden. Freigaben stehen in gateway.mjs. Die Desktop-Konnektoren mit Programmausführung, S3-Sync und native Systemintegration gehören nicht zum Webumfang.

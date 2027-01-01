# OpenBoard Desktop mit OpenBoard Web verbinden

Der **Web Sync Connector** synchronisiert den gesamten Arbeitsbereich mit einer lokalen Kopie auf Windows, macOS oder Linux. Im Desktop-Client meldest du dich dafür mit einem persönlichen API-Token an. Die Web-App muss über den Browser des Client-Rechners erreichbar sein.

**Vor dem ersten Abgleich** beide Datenbestände inklusive Anhängen sichern. Beginne mit einem leeren lokalen Arbeitsbereich und einem befüllten Server. Jeder Rechner braucht eine eigene Datenbank mit eigener Geräte-ID. Keine SQLite-Datei zwischen Geräten kopieren und keinen zweiten Sync-Dienst für denselben Bestand aktivieren.

## 1. Serveradresse testen

Öffne zum Beispiel `https://board.example.org/health`. Der Server sollte `ok` zurückgeben. Für den Connector verwendest du nur `https://board.example.org`, ohne `/health` oder `/api`.

HTTP funktioniert nur über Loopback. Wenn Docker auf einem anderen Rechner an 127.0.0.1 gebunden ist, kannst du vom Client einen SSH-Tunnel öffnen. Ersetze Benutzer, Host und bei Bedarf den rechten Port durch deine Werte.

```sh
ssh -N -L 127.0.0.1:18090:127.0.0.1:8090 benutzer@docker-host
```

Lass den Tunnel offen und nutze `http://127.0.0.1:18090` als Serveradresse. Ohne Tunnel verweist 127.0.0.1 auf den Client selbst.

## 2. In der Web-App ein Gerät autorisieren

1. Anmelden und **Mein Konto** oder **Benutzerverwaltung** öffnen.
2. Unter **Persönliche API-Tokens · Web Sync** einen eindeutigen Gerätenamen wie „Notebook Wien“ und die Laufzeit wählen.
3. Für einen reinen Download **Nur lesen** wählen. Für Änderungen in beide Richtungen **Synchronisieren** wählen, sofern deine Rolle das erlaubt.
4. **Token erstellen** anklicken und den einmal angezeigten Wert sicher kopieren. Pro Gerät einen eigenen Token anlegen. Das Kontopasswort bleibt in der Web-App.

## 3. Passendes Paket installieren

Lade unter [OpenBoard Web 0.3.0 – Assets](https://github.com/Kilowatt-W/openboard-api/releases/tag/v0.3.0) das passende ZIP und `SHA256SUMS` herunter. Die Testpakete sind unsigniert.

| Client | Intel oder AMD 64 Bit | ARM64 |
|---|---|---|
| Windows | OpenBoard-Web-Sync-windows-amd64.zip | OpenBoard-Web-Sync-windows-arm64.zip |
| macOS | OpenBoard-Web-Sync-darwin-amd64.zip | OpenBoard-Web-Sync-darwin-arm64.zip (Apple Silicon) |
| Linux | OpenBoard-Web-Sync-linux-amd64.zip | OpenBoard-Web-Sync-linux-arm64.zip |

Prüfsumme vergleichen und das komplette ZIP entpacken. Unter macOS und Linux im entpackten Ordner `web-sync` bei Bedarf `chmod +x bin/web-sync` ausführen.

In der [Original-App](https://github.com/igorsyrbu/openboard) unter **Settings → Connectors → Add** den Ordner **web-sync** mit der Datei `connector.json` auswählen. Alternativ mit der Original-CLI installieren und den Pfad anpassen.

```sh
openboard connector add /pfad/zu/web-sync --yes
```

## 4. Verbindung einrichten und testen

| Feld in OpenBoard Web Sync | Eingabe |
|---|---|
| OpenBoard Web URL | Serveradresse aus Schritt 1 |
| Personal API token | Token aus Schritt 2 im Geheimnisfeld |
| Workspace sync | `download` für Empfang oder `both` für beide Richtungen |
| Include attachments | Standardmäßig aktiv, maximal 10 MiB je Datei |
| Propagate removal of previously synced attachments | Anfangs ausgeschaltet lassen. Sonst werden auch Löschungen bereits synchronisierter Anhänge übertragen. |

**Validate** ausführen, anschließend aktivieren und **Run Now** wählen. Eine Testaufgabe im Browser anlegen und den nächsten Abgleich prüfen. Bei geöffneter App läuft er jede Minute. Alternativ startet `openboard connector run web-sync` einen Lauf.

Bei `both` mit Synchronisationsrecht die Aufgabe lokal umbenennen und nach dem Abgleich im Browser nachsehen. Bearbeiter nutzen vorhandene Projekte und Spalten. Nur Administratoren synchronisieren auch Projektdefinitionen.

**Achtung bei vorhandenen lokalen Daten** – `both` kann bereits beim ersten Lauf lokale Daten und Löschungen hochladen. Gleichnamige Projekte mit verschiedenen IDs bleiben getrennt. Auch Änderungen aus dem Download-Modus bleiben lokal erhalten. Vor einem Wechsel der Richtung, des Servers oder des Kontos Daten prüfen, sichern und den Connector zurücksetzen.

## Wenn der Abgleich ausbleibt

- **Verbindung fehlgeschlagen** – Adresse, HTTPS-Zertifikat oder SSH-Tunnel prüfen und den Health-Test wiederholen.
- **Anmeldung abgelehnt** – Laufzeit und Rechte prüfen. Nach Passwort- oder Rollenwechsel einen neuen Token erstellen. Unter „Zuletzt“ in der Web-App siehst du die letzte Nutzung.
- **Nur Download möglich** – Tokenrecht, Benutzerrolle und `both` prüfen. Bei Konflikten den Verlauf und das Connector-Protokoll ansehen.
- **Gerät entfernen** – Connector deaktivieren und den Token in der Web-App widerrufen. Lokale Daten bleiben auf dem Gerät erhalten.

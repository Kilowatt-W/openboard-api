#!/usr/bin/env bash
# OpenBoard Web Preview 1 – Neuinstallation auf einem Linux-Docker-Host
set -euo pipefail
umask 077

fail() { printf 'Abbruch: %s\n' "$*" >&2; exit 1; }

choose_root() {
  printf 'Wo soll OpenBoard Web installiert werden?\n'
  printf '  1) Home-Verzeichnis (%s/openboard-web) [Standard]\n' "$HOME"
  printf '  2) /opt/openboard-web\n  3) Eigenes Basisverzeichnis\n  q) Abbrechen\n'
  printf 'Auswahl [1]: '
  IFS= read -r choice || fail 'Keine Eingabe erhalten.'
  case "$choice" in
    ''|1) base=$HOME ;;
    2) base=/opt ;;
    3)
      printf 'Vorhandenes Basisverzeichnis (absoluter Pfad, z. B. /srv/docker): '
      IFS= read -r base || fail 'Keine Eingabe erhalten.'
      [[ "$base" == /* ]] || fail 'Bitte einen absoluten Pfad angeben.'
      ;;
    q|Q) printf 'Installation abgebrochen.\n'; exit 0 ;;
    *) fail 'Bitte 1, 2, 3 oder q wählen.' ;;
  esac
  [[ "$base" == /* && -d "$base" ]] || fail 'Das Basisverzeichnis fehlt.'
  target="$(cd -- "$base" && pwd -P)/openboard-web"
  [[ ! -e "$target" && ! -L "$target" ]] || fail "$target existiert bereits. Es wird nichts überschrieben."
  printf 'Installationsordner: %s\n' "$target"
}

choose_project() {
  local project=openboard-web suffix=1 existing containers networks reply
  while true; do
    existing=$(docker volume ls -q --filter "name=^${project}_board$") || fail 'Volume-Prüfung fehlgeschlagen.'
    containers=$(docker ps -a --filter "label=com.docker.compose.project=$project" --format '{{.Names}} ({{.Status}}) {{.Ports}}') || fail 'Container-Prüfung fehlgeschlagen.'
    networks=$(docker network ls -q --filter "name=^${project}_default$") || fail 'Netzwerk-Prüfung fehlgeschlagen.'
    if [[ -z "$existing$containers$networks" ]]; then break; fi
    printf '\nDer Compose-Projektname %s ist belegt.\n' "$project"
    if [[ -n "$existing" ]]; then
      printf '  Vorhandenes Volume: %s\n' "$existing"
    fi
    if [[ -n "$containers" ]]; then
      printf '  Vorhandene Container (auch gestoppte):\n%s\n' "$containers"
    fi
    if [[ -n "$networks" ]]; then
      printf '  Vorhandenes Netzwerk: %s_default\n' "$project"
    fi
    suffix=$((suffix + 1))
    project="openboard-web-$suffix"
  done
  if (( suffix > 1 )); then
    printf 'Alle bisherigen Ressourcen bleiben unverändert. Es werden keine Daten übernommen.\n'
    printf 'Neue, getrennte Installation als %s einrichten? [j/N] ' "$project"
    IFS= read -r reply || fail 'Keine Bestätigung erhalten.'
    case "$reply" in
      j|J|ja|Ja|JA) ;;
      *) fail 'Keine Neuinstallation. Vorhandene Installation und Sicherungen prüfen.' ;;
    esac
  fi
  export COMPOSE_PROJECT_NAME="$project"
  printf 'Compose-Projekt: %s\n' "$project"
  if [[ -z "$data_dir" ]]; then printf 'Neues Datenvolume: %s_board\n' "$project"; fi
}

choose_storage() {
  printf 'Wo sollen Datenbank, Konten, Anhänge und Sicherungen liegen?\n'
  printf '  1) Docker-Volume [Standard]\n'
  printf '  2) Lokaler Ordner auf diesem Docker-Host\n  q) Abbrechen\n'
  printf 'Auswahl [1]: '
  IFS= read -r storage || fail 'Keine Eingabe erhalten.'
  data_dir=''
  case "$storage" in
    ''|1) printf 'Datenablage: Docker-Volume\n'; return ;;
    2)
      printf 'Neuer absoluter Datenordner [%s/data]: ' "$target"
      IFS= read -r data_dir || fail 'Keine Eingabe erhalten.'
      [[ -n "$data_dir" ]] || data_dir="$target/data"
      [[ "$data_dir" == /* && "$data_dir" != */ && "$data_dir" != *:* && "$data_dir" != *'$'* && "$data_dir" != *"'"* && "$data_dir" != *[[:cntrl:]]* ]] ||
        fail 'Absoluten Pfad ohne abschließenden Schrägstrich, Doppelpunkt, Dollarzeichen oder Apostroph eingeben.'
      parent=$(dirname -- "$data_dir")
      if [[ "$parent" != "$target" ]]; then
        [[ -d "$parent" && -w "$parent" ]] || fail 'Übergeordneter Ordner muss existieren und beschreibbar sein.'
      fi
      [[ "$data_dir" != "$target" && ! -e "$data_dir" && ! -L "$data_dir" ]] ||
        fail 'Bitte einen neuen, noch nicht vorhandenen Datenordner wählen.'
      printf 'Datenablage: %s\n' "$data_dir"
      ;;
    q|Q) printf 'Installation abgebrochen.\n'; exit 0 ;;
    *) fail 'Bitte 1, 2 oder q wählen.' ;;
  esac
}

configure_storage() {
  [[ -n "$data_dir" ]] || return 0
  mkdir -m 700 -- "$data_dir"
  chmod 700 -- "$data_dir"
  uid=$(id -u)
  gid=$(id -g)
  if [[ "$uid" == 0 ]]; then
    uid=10001
    gid=10001
    chown --no-dereference "$uid:$gid" "$data_dir"
  fi
  # Compose combines volume entries by container target. Replace only /data.
  cat > compose.override.yaml <<YAML
services:
  openboard:
    user: "$uid:$gid"
    volumes:
      - type: bind
        source: '$data_dir'
        target: /data
        bind:
          create_host_path: false
YAML
}

# Probe the exact TCP endpoint and Docker's published ports. No service is stopped.
probe_port() {
  python3 - "$1" "$2" <<'PY'
import errno, ipaddress, re, socket, subprocess, sys
host, value = sys.argv[1:]
port = int(value)
try:
    ip = ipaddress.IPv4Address(host)
    if ip.is_multicast or ip.is_reserved or (ip.is_unspecified and host != '0.0.0.0'):
        raise ValueError()
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind((host, port))
        sock.listen(1)
except ValueError:
    sys.exit(2)
except OSError as exc:
    if exc.errno == errno.EADDRINUSE:
        sys.exit(1)
    if exc.errno == errno.EADDRNOTAVAIL:
        sys.exit(2)
    print(exc, file=sys.stderr)
    sys.exit(3)
if not port:
    sys.exit(0)
ports = subprocess.run(['docker','ps','--format','{{.Ports}}'],capture_output=True,text=True)
if ports.returncode:
    sys.exit(3)
for addr,first,last in re.findall(r'([0-9.]+|\[::\]):(\d+)(?:-(\d+))?->[^,\s]+/tcp',ports.stdout):
    if (addr in ('0.0.0.0','[::]',host) or host == '0.0.0.0') and int(first)<=port<=int(last or first):
        sys.exit(1)
PY
}

choose_port() {
  while true; do
    printf 'TCP-Port [%s]: ' "$suggested"
    IFS= read -r value || fail 'Keine Eingabe erhalten.'
    case "$value" in q|Q) exit 0 ;; '') value=$suggested ;; esac
    if [[ ! "$value" =~ ^[0-9]{1,5}$ ]] || (( 10#$value < 1 || 10#$value > 65535 )); then
      printf 'Bitte einen TCP-Port von 1 bis 65535 eingeben.\n'
      continue
    fi
    port=$((10#$value))
    if probe_port "$bind" "$port"; then
      printf 'Frei: %s:%s\n' "$bind" "$port"
      return 0
    else
      case $? in
        1) printf '%s:%s ist belegt. Anderen Port wählen oder q zum Abbrechen.\n' "$bind" "$port"
           suggested=$((port % 65535 + 1)) ;;
        2) fail 'Die IP-Adresse ist auf diesem Host nicht verfügbar.' ;;
        *) fail 'Portprüfung nicht möglich. Berechtigungen und Docker-Zugriff prüfen.' ;;
      esac
    fi
  done
}

choose_network() {
  while true; do
    printf 'Soll OpenBoard nur lokal an 127.0.0.1 gebunden werden?\n'
    printf '  1) Ja, nur lokal (auch für SSH-Tunnel und lokalen Reverse Proxy) [Standard]\n'
    printf '  2) Nein, an eine bestimmte IPv4-Adresse dieses Servers\n'
    printf '  3) Nein, an alle IPv4-Schnittstellen (0.0.0.0)\n  q) Abbrechen\nAuswahl [1]: '
    IFS= read -r choice || fail 'Keine Eingabe erhalten.'
    case "$choice" in
      ''|1|j|J|ja|Ja) bind=127.0.0.1 ;;
      2)
        printf 'IPv4-Adresse des Docker-Hosts: '
        IFS= read -r bind || fail 'Keine Eingabe erhalten.'
        if [[ "$bind" == 0.0.0.0 ]] || ! probe_port "$bind" 0; then
          printf 'Keine gültige, verfügbare Host-IPv4-Adresse.\n'
          continue
        fi ;;
      3) bind=0.0.0.0 ;;
      q|Q) exit 0 ;;
      *) printf 'Bitte 1, 2, 3 oder q wählen.\n'; continue ;;
    esac
    if [[ "$bind" != 127.* ]]; then
      printf 'Achtung: Direkter HTTP-Zugriff ist unverschlüsselt. Je nach Netzwerk kann der Port aus dem Internet erreichbar sein.\n'
      printf 'Bindung an %s wirklich freigeben? [j/N] ' "$bind"
      IFS= read -r answer || fail 'Keine Eingabe erhalten.'
      case "$answer" in j|J|ja|Ja|JA) ;; q|Q) exit 0 ;; *) continue ;; esac
    fi
    break
  done
  suggested=8090
  choose_port
}

installation_summary() {
  local url="http://$host:$port" repo=https://github.com/Kilowatt-W/openboard-api
  local address ssh_target ssh_port client_address client_port user
  printf '\n============================================================\n'
  printf '  OpenBoard Web 0.1.0 Preview 1 · Installation erfolgreich\n'
  printf '============================================================\n'
  printf '\nZUGRIFF\n'
  printf '  Weboberfläche    %s/\n' "$url"
  printf '  Status           %s/health  (ok)\n' "$url"
  printf '  Bindung          %s:%s → Container-Port 8080\n' "$bind" "$port"
  if [[ "$bind" == 0.0.0.0 ]]; then
    printf '  Alle IPv4-Schnittstellen sind freigegeben. Mögliche Netzwerkadressen:\n'
    while IFS= read -r address; do
      [[ "$address" == *.* && "$address" != 127.* ]] || continue
      printf '                   http://%s:%s/\n' "$address" "$port"
    done < <(
      if command -v ip >/dev/null; then
        ip -o -4 addr show scope global | awk '$2 !~ /^(docker|br-|veth)/ {split($4,a,"/");print a[1]}'
      else
        hostname -I 2>/dev/null | tr ' ' '\n'
      fi
    )
    printf '  Von anderen Geräten die erreichbare Server-IP verwenden.\n'
  fi
  if [[ "$bind" == 127.* ]]; then
    printf '  Nur auf dem Docker-Host direkt erreichbar.\n'
    user=$(id -un)
    read -r client_address client_port ssh_target ssh_port <<< "${SSH_CONNECTION:-}"
    [[ -n "$ssh_target" ]] || ssh_target=SERVER
    [[ "$ssh_port" =~ ^[0-9]+$ ]] || ssh_port=22
    printf '  SSH-Tunnel auf dem eigenen PC (SSH-Ziel ggf. anpassen):\n'
    printf '  ssh -N -p %s -L 127.0.0.1:%s:%s:%s %q\n' "$ssh_port" "$port" "$bind" "$port" "$user@$ssh_target"
    printf '  Danach im Browser auf dem PC: http://127.0.0.1:%s/\n' "$port"
  else
    printf '  Achtung: HTTP ist unverschlüsselt. Für externe Zugriffe HTTPS einrichten.\n'
  fi
  printf '\nERSTANMELDUNG\n'
  printf '  Benutzer         admin\n'
  printf '  Startpasswort    ADMIN_PASSWORD in %s/.env\n' "$target"
  printf '  Nach dem Anmelden unter Benutzerverwaltung das Passwort ändern.\n'
  printf '\nINSTALLATION UND DATEN\n'
  printf '  Compose-Projekt  %s\n' "$COMPOSE_PROJECT_NAME"
  printf '  Projektordner    %s\n' "$target"
  printf '  Konfiguration    %s/compose.yaml und .env\n' "$target"
  if [[ -n "$data_dir" ]]; then
    printf '  Lokaler Ordner   %s → /data\n' "$data_dir"
    printf '  Zusatzdatei      %s/compose.override.yaml (bei Updates behalten)\n' "$target"
  else
    printf '  Docker-Volume    %s_board → /data\n' "$COMPOSE_PROJECT_NAME"
  fi
  printf '  Daten im Container: /data/OpenBoard.sqlite, /data/accounts.sqlite\n'
  printf '  Anhänge: /data/attachments/ · JSON-Sicherungen: /data/backups/\n'
  printf '  Für vollständige Sicherungen den gesamten Inhalt von /data extern sichern.\n'
  printf '\nVERWALTUNG\n'
  printf '  cd %q\n' "$target"
  printf '  docker compose ps\n'
  printf '  docker compose logs --tail 100 -f openboard\n'
  printf '  docker compose restart openboard\n'
  printf '  docker compose stop\n'
  printf '  docker compose start\n'
  printf '\nLINKS UND DESKTOP-SYNC\n'
  printf '  Projekt          %s\n' "$repo"
  printf '  Installation     %s/blob/main/INSTALLATION.md\n' "$repo"
  printf '  Downloads        %s/releases/tag/v0.1.0-preview.1\n' "$repo"
  printf '  Connector        %s/tree/main/connector\n' "$repo"
  printf '  Fehler melden    %s/issues\n' "$repo"
  printf '  Persönliches Token unter Mein Konto bzw. Benutzerverwaltung erstellen.\n'
  printf '  Für externe Desktop-Clients ist eine HTTPS-Adresse erforderlich.\n'
  printf '============================================================\n'
}

main() {
  choose_root
  choose_storage
  for cmd in docker curl unzip openssl sha256sum mktemp sed python3; do
    command -v "$cmd" >/dev/null || fail "Programm fehlt: $cmd"
  done
  docker info >/dev/null || fail 'Docker ist nicht erreichbar.'
  docker compose version >/dev/null || fail 'Docker Compose fehlt.'
  unset ADMIN_PASSWORD COMPOSE_FILE PORT BIND_ADDRESS
  endpoint=${DOCKER_HOST:-$(docker context inspect --format '{{.Endpoints.docker.Host}}')}
  [[ "$endpoint" == unix://* ]] || fail 'Für die lokale Portprüfung bitte direkt auf dem Docker-Host installieren.'
  choose_project

  choose_network
  archive=$(mktemp)
  trap 'rm -f -- "$archive"' EXIT
  curl -fsSL -o "$archive" https://github.com/Kilowatt-W/openboard-api/releases/download/v0.1.0-preview.1/OpenBoard-Web.zip
  expected=9d3e515c742b5ba0172fa1a2ca81cd2a34ae6e93e2842f1da9a81054f2c202d1
  actual=$(sha256sum < "$archive")
  [[ "$actual" == "$expected  -" ]] || fail 'Prüfsumme der ZIP stimmt nicht.'

  if [[ "$target" == /opt/openboard-web && ! -w /opt ]]; then
    command -v sudo >/dev/null || fail 'Für /opt wird sudo benötigt.'
    printf 'Für den neuen Ordner unter /opt wird sudo verwendet.\n'
    sudo mkdir -m 700 -- /opt/openboard-web
    sudo chown --no-dereference "$(id -u):$(id -g)" /opt/openboard-web
  else
    mkdir -m 700 -- "$target" || fail 'Ordner konnte nicht angelegt werden. Schreibrechte prüfen.'
  fi
  cd -- "$target"
  chmod 700 .
  # Static files copied into the container must be readable by its non-root user.
  (umask 022; unzip -q "$archive")
  # Preview 1 originally hard-coded the loopback address.
  sed -i 's/127\.0\.0\.1:${PORT:-8090}:8080/${BIND_ADDRESS:-127.0.0.1}:${PORT:-8090}:8080/' compose.yaml
  grep -Fq '${BIND_ADDRESS:-127.0.0.1}:${PORT:-8090}:8080' compose.yaml || fail 'Portzuordnung nicht erkannt.'
  secret=$(openssl rand -hex 24)
  printf 'COMPOSE_PROJECT_NAME=%s\n' "$COMPOSE_PROJECT_NAME" > .env
  printf 'ADMIN_PASSWORD=%s\n' "$secret" >> .env
  printf 'BIND_ADDRESS=%s\nPORT=%s\n' "$bind" "$port" >> .env
  chmod 600 .env
  unset secret
  configure_storage
  printf 'Für spätere Befehle: cd %q\n' "$target"
  docker compose config --quiet
  docker compose build
  if probe_port "$bind" "$port"; then
    printf 'Port vor dem Start erneut geprüft.\n'
  else
    [[ $? == 1 ]] || fail 'Portprüfung vor dem Start fehlgeschlagen.'
    printf 'Port %s wurde während des Builds belegt.\n' "$port"
    suggested=$((port % 65535 + 1))
    choose_port
    sed -i "s/^PORT=.*/PORT=$port/" .env
  fi
  docker compose up -d --no-build --wait
  docker compose ps
  host=$bind
  if [[ "$host" == 0.0.0.0 ]]; then host=127.0.0.1; fi
  [[ "$(curl --noproxy '*' -fsS "http://$host:$port/health")" == ok ]] ||
    fail 'Gesundheitsprüfung fehlgeschlagen. Bitte docker compose logs openboard prüfen.'
  installation_summary
}

if [[ "$0" == "$BASH_SOURCE" ]]; then
  main
fi

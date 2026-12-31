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

choose_storage() {
  printf 'Wo sollen Datenbank, Konten, Anhänge und Sicherungen liegen?\n'
  printf '  1) Docker-Volume openboard-web_board [Standard]\n'
  printf '  2) Lokaler Ordner auf diesem Docker-Host\n  q) Abbrechen\n'
  printf 'Auswahl [1]: '
  IFS= read -r storage || fail 'Keine Eingabe erhalten.'
  data_dir=''
  case "$storage" in
    ''|1) printf 'Datenablage: Docker-Volume openboard-web_board\n'; return ;;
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

main() {
  choose_root
  choose_storage
  for cmd in docker curl unzip openssl sha256sum mktemp; do
    command -v "$cmd" >/dev/null || fail "Programm fehlt: $cmd"
  done
  docker info >/dev/null || fail 'Docker ist nicht erreichbar.'
  docker compose version >/dev/null || fail 'Docker Compose fehlt.'
  # A different installation path would still use this Compose project and volume.
  export COMPOSE_PROJECT_NAME=openboard-web
  unset ADMIN_PASSWORD COMPOSE_FILE PORT
  existing=$(docker volume ls -q --filter 'name=^openboard-web_board$')
  containers=$(docker ps -aq --filter 'label=com.docker.compose.project=openboard-web')
  [[ -z "$existing$containers" ]] || fail 'OpenBoard-Volume oder Container schon vorhanden. Bestehende Installation prüfen.'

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
  secret=$(openssl rand -hex 24)
  printf 'ADMIN_PASSWORD=%s\n' "$secret" > .env
  chmod 600 .env
  unset secret
  configure_storage
  printf 'Für spätere Befehle: cd %q\n' "$target"
  docker compose config --quiet
  docker compose up -d --build --wait
  docker compose ps
  curl -fsS http://127.0.0.1:8090/health
  printf '\nOpenBoard Web läuft auf http://127.0.0.1:8090\n'
  printf 'Erstanmeldung: admin · Passwort in %s/.env\n' "$target"
}

if [[ "$0" == "$BASH_SOURCE" ]]; then
  main
fi

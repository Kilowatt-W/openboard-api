#!/usr/bin/env bash
# OpenBoard Web 0.3.2 – lokale Wiederherstellung
set -euo pipefail
umask 077
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
fail() { printf 'Abbruch: %s\n' "$*" >&2; exit 1; }
unset COMPOSE_PROJECT_NAME PORT ADMIN_PASSWORD BIND_ADDRESS MIN_PASSWORD_LENGTH
[[ -z "${COMPOSE_FILE:-}" && -f compose.yaml && -f .env && ! -L .env && ! -L backups ]] || fail 'Standardinstallation erforderlich.'
exec 9>.openboard-maintenance.lock
flock -n 9 || fail 'Eine Wartung läuft bereits.'
shopt -s nullglob
choices=()
for dir in backups/????????T??????Z-*; do
  [[ -d "$dir" && ! -L "$dir" && -f "$dir/SHA256SUMS" && -f "$dir/.env" && -f "$dir/data.tar.gz" ]] || continue
  choices=("$dir" "${choices[@]}")
done
(( ${#choices[@]} )) || fail 'Keine vollständigen Sicherungen in backups/ gefunden.'
printf 'Sicherungen (UTC, neueste zuerst)\n'
for i in "${!choices[@]}"; do
  printf '  %d) %s  %s\n' "$((i+1))" "${choices[i]##*/}" "$(du -h "${choices[i]}/data.tar.gz" | cut -f1)"
done
read -r -p 'Nummer oder q zum Abbrechen: ' n
[[ $n != q && $n != Q ]] || exit 0
[[ $n =~ ^[1-9][0-9]{0,7}$ ]] && (( n <= ${#choices[@]} )) || fail 'Ungültige Nummer.'
chosen=${choices[n-1]}
(
  cd "$chosen"
  for f in SHA256SUMS data.tar.gz .env compose.yaml compose.override.yaml; do
    [[ ! -L "$f" ]] || fail 'Links in der Sicherung nicht erlaubt.'
  done
  grep -Eq '^[0-9a-f]{64}  data\.tar\.gz$' SHA256SUMS
  grep -Eq '^[0-9a-f]{64}  \.env$' SHA256SUMS
  if grep -Evq '^[0-9a-f]{64}  (data\.tar\.gz|\.env|compose(\.override)?\.yaml)$' SHA256SUMS; then fail 'Unbekannte Prüfsummendatei.'; fi
  sha256sum -c --strict SHA256SUMS
  gzip -t data.tar.gz
  python3 - <<'PY'
import tarfile
from pathlib import PurePosixPath
required={'data/OpenBoard.sqlite','data/accounts.sqlite'}
with tarfile.open('data.tar.gz','r|gz') as archive:
    for m in archive:
        p=PurePosixPath(m.name)
        if not (m.isfile() or m.isdir()) or p.parts[:1]!=('data',) or '..' in p.parts or '.restore-stage' in p.parts:
            raise SystemExit('Unsicherer Archivpfad oder Dateityp.')
        if m.name in required and m.isfile() and archive.extractfile(m).read(16)==b'SQLite format 3\0':
            required.remove(m.name)
if required: raise SystemExit('SQLite-Datenbanken fehlen oder sind ungültig.')
PY
)
id=$(docker compose ps -q openboard)
[[ -n "$id" && "$id" != *$'\n'* ]] || fail 'Genau eine laufende Instanz erforderlich.'
[[ $(docker inspect -f '{{range .Mounts}}{{println .Destination}}{{end}}' "$id") == /data ]] || fail 'Zusätzliche Mounts werden nicht unterstützt.'
owner=$(docker inspect -f '{{.Config.User}}' "$id")
[[ "$owner" =~ ^[0-9]+(:[0-9]+)?$ ]] || fail 'Numerische Container-Benutzer-ID erforderlich.'
image=$(docker inspect -f '{{.Image}}' "$id")
[[ $(docker compose --env-file "$chosen/.env" ps -q openboard) == "$id" ]] || fail 'Backup gehört zu einem anderen Compose-Projekt.'
docker compose --env-file "$chosen/.env" config --quiet
printf 'Ersetze /data und .env durch %s. Konten, Tokens, Port und Bindung werden zurückgesetzt.\n' "$chosen"
read -r -p "Zur Bestätigung RESTORE $n eingeben: " answer
[[ "$answer" == "RESTORE $n" ]] || fail 'Keine Änderung.'

backup_web() (
  set -euo pipefail
  local id=$1 src dest
  src=$(docker inspect -f '{{range .Mounts}}{{.Source}}{{end}}' "$id")
  [[ ! -L backups ]] || fail 'Backup-Verzeichnis darf kein Link sein.'
  case "$(pwd -P)/backups/" in "$src/"*) fail 'Backup-Ziel liegt im Datenordner.' ;; esac
  mkdir -p backups
  dest=$(mktemp -d "backups/$(date -u +%Y%m%dT%H%M%SZ)-XXXXXXXX")
  printf 'Sichere .env und /data unter %s/%s ...\n' "$PWD" "$dest"
  cp .env "$dest/.env"
  chmod 600 "$dest/.env"
  cmp .env "$dest/.env"
  for f in compose.yaml compose.override.yaml; do
    if [[ -f "$f" ]]; then cp "$f" "$dest/"; fi
  done
  trap 'docker start "$id" >/dev/null || echo "Neustart fehlgeschlagen. Bitte docker compose start openboard ausführen." >&2' EXIT
  docker stop -t 60 "$id" >/dev/null
  docker cp "$id:/data" - | gzip > "$dest/data.tar.gz.part"

  gzip -t "$dest/data.tar.gz.part"
  python3 - "$dest/data.tar.gz.part" <<'PY'
import sys,tarfile
with tarfile.open(sys.argv[1], 'r|gz') as archive:
    required={'data/accounts.sqlite','data/OpenBoard.sqlite'}
    for member in archive:
        if member.isfile() and member.size:
            required.discard(member.name)
    if required:
        sys.exit('Backup unvollständig: '+', '.join(sorted(required)))
PY
  mv "$dest/data.tar.gz.part" "$dest/data.tar.gz"
  (cd "$dest"; sha256sum .env data.tar.gz compose*.yaml > SHA256SUMS; sha256sum -c SHA256SUMS)
  printf 'Geprüftes Backup: %s/%s\n' "$PWD" "$dest"
  trap - EXIT
)
# Keep the original container stopped between the safety snapshot and the swap.
backup_web "$id"
trap 'docker start "$id" >/dev/null || true' EXIT
tmp=$(mktemp .env.restore.XXXXXXXX)
helper() { docker run --rm -i --network none --user "$owner" --volumes-from "$id" --entrypoint sh "$image" -ec "$1"; }
cp "$chosen/.env" "$tmp"
chmod 600 "$tmp"
helper '
  cd /data
  mkdir .restore-stage
  trap "rm -rf .restore-stage" EXIT
  mkdir .restore-stage/new .restore-stage/old
  tar -xzf - --no-same-owner --strip-components=1 -C .restore-stage/new
  test -s .restore-stage/new/accounts.sqlite
  test -s .restore-stage/new/OpenBoard.sqlite
  rollback() {
    trap - EXIT
    if [ -e .restore-stage/installing ]; then
      for f in * .[!.]* ..?*; do
        [ "$f" != .restore-stage ] && [ -e "$f" ] || continue
        mv -- "$f" .restore-stage/new/
      done
    fi
    for f in .restore-stage/old/* .restore-stage/old/.[!.]* .restore-stage/old/..?*; do
      [ -e "$f" ] || [ -L "$f" ] || continue
      mv -- "$f" .
    done
    rm -rf .restore-stage
  }
  trap rollback EXIT
  for f in * .[!.]* ..?*; do
    [ "$f" != .restore-stage ] || continue
    [ -e "$f" ] || [ -L "$f" ] || continue
    mv -- "$f" .restore-stage/old/
  done
  touch .restore-stage/installing
  for f in .restore-stage/new/* .restore-stage/new/.[!.]* .restore-stage/new/..?*; do
    [ -e "$f" ] || continue
    mv -- "$f" .
  done
  trap - EXIT
  rm -rf .restore-stage
' < "$chosen/data.tar.gz"
mv -f "$tmp" .env
trap - EXIT
docker compose up -d --force-recreate --no-build --wait openboard
printf 'Wiederherstellung aus %s abgeschlossen. Bitte neu anmelden.\n' "$chosen"

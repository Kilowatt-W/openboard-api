#!/usr/bin/env bash
set -euo pipefail
umask 077
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
[[ $# == 0 && -f compose.yaml && -f gateway.mjs && -f .env ]] || {
  echo 'Bitte bash update.sh im OpenBoard-Installationsordner verwenden.' >&2
  exit 1
}
installer=$(mktemp)
trap 'rm -f -- "$installer"' EXIT
curl -fsSL https://raw.githubusercontent.com/Kilowatt-W/openboard-api/main/install.sh -o "$installer"
grep -q '^backup_web()' "$installer" || { echo 'Update-Installer nicht verfügbar.' >&2; exit 1; }
bash "$installer" --update

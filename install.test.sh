#!/usr/bin/env bash
set -euo pipefail
source ./install.sh
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp/home dir"
mkdir "$HOME" "$tmp/custom root"
choose_root <<< '' >/dev/null
[[ "$target" == "$HOME/openboard-web" ]]
choose_root <<< 1 >/dev/null
[[ "$target" == "$HOME/openboard-web" ]]
choose_root <<< $'3\n'"$tmp/custom root" >/dev/null
[[ "$target" == "$tmp/custom root/openboard-web" ]]
mkdir "$target"
if (choose_root <<< $'3\n'"$tmp/custom root" >/dev/null 2>&1); then exit 1; fi
if (choose_root <<< $'3\nrelative' >/dev/null 2>&1); then exit 1; fi
if (choose_root <<< 9 >/dev/null 2>&1); then exit 1; fi
if (choose_root </dev/null >/dev/null 2>&1); then exit 1; fi
(choose_root <<< q >/dev/null; exit 1)
if [[ "$OSTYPE" == linux* ]]; then
  choose_root <<< 2 >/dev/null
  [[ "$target" == /opt/openboard-web ]]
fi
printf 'Directory selection OK\n'
choose_root <<< 1 >/dev/null
choose_storage <<< '' >/dev/null
[[ -z "$data_dir" ]]
choose_storage <<< $'2\n' >/dev/null
[[ "$data_dir" == "$target/data" ]]
choose_storage <<< $'2\n'"$tmp/custom root/board data" >/dev/null
[[ "$data_dir" == "$tmp/custom root/board data" ]]
if (choose_storage <<< $'2\n'"$tmp/custom root" >/dev/null 2>&1); then exit 1; fi
if (choose_storage <<< $'2\nrelative' >/dev/null 2>&1); then exit 1; fi
if (choose_storage <<< $'2\n'"$tmp/missing/data" >/dev/null 2>&1); then exit 1; fi
if (choose_storage <<< 3 >/dev/null 2>&1); then exit 1; fi
(choose_storage <<< q >/dev/null; exit 1)
printf 'Storage selection OK\n'

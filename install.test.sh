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
if [[ "$OSTYPE" == linux* ]]; then
  choose_network <<< $'3\nn\n1\n70000\n0\n8098'
  [[ "$bind" == 127.0.0.1 && "$port" == 8098 ]]
  choose_network <<< $'2\ninvalid\n2\n127.0.0.2\n8099'
  [[ "$bind" == 127.0.0.2 && "$port" == 8099 ]]
  choose_network <<< $'3\nj\n8100'
  [[ "$bind" == 0.0.0.0 && "$port" == 8100 ]]
  echo 'Network selection OK'
fi
target="$HOME/openboard-web"
data_dir=''
COMPOSE_PROJECT_NAME=openboard-web
port=8123
host=127.0.0.1
bind=$host
secret='do-not-print-this'
SSH_CONNECTION='192.0.2.2 50000 192.0.2.4 2222'
output=$(installation_summary)
[[ "$output" == *'http://127.0.0.1:8123/health'* ]]
[[ "$output" == *'-p 2222 -L 127.0.0.1:8123:127.0.0.1:8123'* ]]
[[ "$output" == *'openboard-web_board'* && "$output" != *"$secret"* ]]
data_dir="$tmp/board data"
host=192.0.2.1
bind=$host
output=$(installation_summary)
[[ "$output" == *'http://192.0.2.1:8123/'* && "$output" == *"$data_dir"* ]]
[[ "$output" != *'ssh -N'* && "$output" != *'8090'* ]]
host=127.0.0.1
bind=0.0.0.0
output=$(installation_summary)
[[ "$output" == *'0.0.0.0:8123'* && "$output" != *'http://0.0.0.0'* ]]
echo 'Summary output OK'
(
  # Simulate the original conflict, then a second project with a stopped container.
  docker() {
    case "$*" in
      'volume ls -q --filter name=^openboard-web_board$') echo openboard-web_board ;;
      'ps -a --filter label=com.docker.compose.project=openboard-web-2 '*) echo 'old-board (Exited)' ;;
      'network ls -q --filter name=^openboard-web-3_default$') echo 123 ;;
      *) return 0 ;;
    esac
  }
  data_dir=/opt/openboard-web/data
  if (choose_project <<< '' >/dev/null 2>&1); then exit 1; fi
  choose_project <<< j > "$tmp/project.log"
  [[ "$COMPOSE_PROJECT_NAME" == openboard-web-4 ]]
  grep -q 'openboard-web_board' "$tmp/project.log"
  grep -q 'old-board (Exited)' "$tmp/project.log"
  grep -q 'openboard-web-3_default' "$tmp/project.log"
  docker() { return 0; }
  choose_project </dev/null >/dev/null
  [[ "$COMPOSE_PROJECT_NAME" == openboard-web ]]
)
echo 'Collision handling OK'

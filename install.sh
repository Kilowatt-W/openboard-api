#!/usr/bin/env bash
# OpenBoard Web 0.3.2 – Neuinstallation auf einem Linux-Docker-Host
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
  if [[ ! -L "$target" && -f "$target/.env" && -f "$target/compose.yaml" && -f "$target/gateway.mjs" ]]; then
    printf 'OpenBoard in %s gefunden. Zum Update wechseln? [j/N] ' "$target"
    IFS= read -r choice || exit 1
    case "$choice" in
      j|J|ja|Ja|JA) cd -- "$target"; update_web; exit 0 ;;
      *) printf 'Keine Änderung.\n'; exit 0 ;;
    esac
  fi
  [[ ! -e "$target" && ! -L "$target" ]] || fail "$target existiert bereits. Es wird nichts überschrieben."
  printf 'Installationsordner: %s\n' "$target"
}

cleanup_project() {
  local name=$1
  [[ "$name" =~ ^openboard-web(-[1-9][0-9]*)?$ ]] || fail 'Nur openboard-web oder openboard-web-N erlaubt.'
  # Keep stdin available for confirmations. All Docker invocations use argument lists.
  python3 -c "$(cat <<'PY'
import json, subprocess, sys
project=sys.argv[1]
volume=project+'_board'
network=project+'_default'
prefix='com.docker.compose.'

def docker(*args):
    p=subprocess.run(['docker',*args],capture_output=True,text=True)
    if p.returncode:
        sys.exit('Docker-Vorgang fehlgeschlagen: '+p.stderr.strip())
    return p.stdout.strip()

def inspect(kind,ident):
    return json.loads(docker(kind,'inspect',ident))[0]

def confirmed(phrase):
    try:
        return input('Zur Bestätigung exakt '+phrase+' eingeben, sonst Enter: ')==phrase
    except EOFError:
        return False

def snapshot():
    ids=sorted(docker('ps','-aq','--no-trunc','--filter','label='+prefix+'project='+project).splitlines())
    stopped=[]
    for ident in ids:
        c=inspect('container',ident)
        labels=c['Config'].get('Labels') or {}
        state=c['State']['Status']
        print('Container:',c['Name'],state)
        if labels.get(prefix+'project')!=project or labels.get(prefix+'service')!='openboard':
            sys.exit('Abbruch: Fremder Dienst im Projekt.')
        if state not in ('created','exited') or c['State']['Running']:
            sys.exit('Abbruch: Aktiver Container. Erst im richtigen Projektordner docker compose stop ausführen.')
        stopped.append(ident)
    net=None
    if network in docker('network','ls','--format','{{.Name}}').splitlines():
        obj=inspect('network',network)
        labels=obj.get('Labels') or {}
        if labels.get(prefix+'project')!=project or labels.get(prefix+'network')!='default' or obj.get('Containers'):
            sys.exit('Abbruch: Netzwerk fremd oder in Benutzung.')
        net=obj['Id']
        print('Netzwerk:',network)
    vol=None
    if volume in docker('volume','ls','-q').splitlines():
        obj=inspect('volume',volume)
        labels=obj.get('Labels') or {}
        if obj['Name']!=volume or obj['Driver']!='local' or obj.get('Options') or labels.get(prefix+'project',project)!=project or labels.get(prefix+'volume','board')!='board':
            sys.exit('Abbruch: Fremdes oder externes Volume.')
        users=set(docker('ps','-aq','--no-trunc','--filter','volume='+volume).splitlines())
        if users.difference(ids):
            sys.exit('Abbruch: Das Volume wird von einem anderen Container verwendet.')
        vol=(obj.get('CreatedAt'),obj.get('Mountpoint'),labels)
        print('Volume:',volume,'· erstellt',vol[0])
        if prefix+'project' not in labels:
            print('Hinweis: Kein Compose-Projektlabel vorhanden. Herkunft vor dem Löschen prüfen.')
    return stopped,net,vol

print('Bereinigung für',project,'· lokale Ordner, Images und andere Projekte bleiben erhalten.')
before=snapshot()
ids,net,vol=before
if not any(before):
    print('Keine passenden Ressourcen gefunden.')
    sys.exit(0)
if ids or net:
    print('Gestoppte Container samt beschreibbarer Schicht und das Projektnetzwerk entfernen?')
    if not confirmed('BEREINIGEN '+project):
        print('Abgebrochen. Keine Änderung.')
        sys.exit(0)
remove=False
if vol:
    print('ACHTUNG: Löschen des Volumes vernichtet Datenbank, Konten, Anhänge und interne Backups unwiderruflich.')
    print('Nur nach externer Sicherung bestätigen. Enter behält das Volume.')
    remove=confirmed('LOESCHEN '+volume)
if not (ids or net or remove):
    print('Volume bleibt erhalten.')
    sys.exit(0)
print('Erneute Prüfung vor der Bereinigung …')
if before!=snapshot():
    sys.exit('Abbruch: Zustand hat sich geändert.')
for ident in ids:
    docker('container','rm',ident)
if net:
    docker('network','rm',net)
if remove:
    if snapshot()!=([],None,vol):
        sys.exit('Abbruch: Volume oder Zuordnung hat sich geändert.')
    docker('volume','rm',volume)
    print('Volume entfernt:',volume)
elif vol:
    print('Volume bleibt erhalten.')
print('Bereinigung abgeschlossen.')
PY
)" "$name"
}

choose_project() {
  local project suffix existing containers networks reply old
  while true; do
  project=openboard-web
  suffix=1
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
    printf 'j = getrennte Neuinstallation als %s (leer, bisherige Daten bleiben erhalten)\n' "$project"
    printf 'b = alte Docker-Ressourcen prüfen und optional bereinigen\n'
    printf 'Auswahl [j/b/N]: '
    IFS= read -r reply || fail 'Keine Bestätigung erhalten.'
    case "$reply" in
      j|J|ja|Ja|JA) ;;
      b|B)
        printf 'Welches Projekt prüfen? [openboard-web]: '
        IFS= read -r old || fail 'Keine Eingabe erhalten.'
        cleanup_project "${old:-openboard-web}"
        continue ;;
      *) fail 'Keine Neuinstallation. Vorhandene Installation und Sicherungen prüfen.' ;;
    esac
  fi
  break
  done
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
  printf '  OpenBoard Web 0.3.2 · Installation erfolgreich\n'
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
  printf '  Downloads        %s/releases/tag/v0.3.2\n' "$repo"
  printf '  Connector        %s/tree/main/connector\n' "$repo"
  printf '  Fehler melden    %s/issues\n' "$repo"
  printf '  Persönliches Token unter Mein Konto bzw. Benutzerverwaltung erstellen.\n'
  printf '  Für externe Desktop-Clients ist eine HTTPS-Adresse erforderlich.\n'
  printf '============================================================\n'
}

admin_password() {
  local mode=$1 reply service
  [[ -f compose.yaml && -f .env ]] || fail 'Bitte zuerst in den installierten OpenBoard-Projektordner wechseln.'
  unset ADMIN_PASSWORD COMPOSE_FILE COMPOSE_PROJECT_NAME MIN_PASSWORD_LENGTH
  service=$(docker compose ps -q openboard)
  [[ -n "$service" && "$service" != *$'\n'* ]] || fail 'Genau ein laufender OpenBoard-Dienst wird benötigt.'
  printf 'Projektordner: %s\nContainer: %s\n' "$PWD" "$service"
  if [[ "$mode" == --reset-admin ]]; then
    printf 'ADMIN_PASSWORD aus .env für das aktive Konto admin übernehmen?\n'
    printf 'Dies widerruft persönliche Tokens von admin und meldet durch Neustart alle Benutzer ab.\n'
    printf 'Zur Bestätigung exakt RESET admin eingeben: '
    IFS= read -r reply || fail 'Keine Bestätigung erhalten.'
    [[ "$reply" == 'RESET admin' ]] || fail 'Keine Änderung.'
  fi
  # Read the current Compose configuration via stdin. Never put passwords in arguments or logs.
  docker compose config --format json | docker exec -i "$service" node -e "$(cat <<'JS'
const {readFileSync,statSync}=require('node:fs')
const {DatabaseSync}=require('node:sqlite')
const {scryptSync,randomBytes,timingSafeEqual}=require('node:crypto')
const reset=process.argv[1]==='--reset-admin'
try{
 const env=JSON.parse(readFileSync(0,'utf8')).services.openboard.environment
 const pass=env.ADMIN_PASSWORD
 const min=Number(env.MIN_PASSWORD_LENGTH||10)
 if(!Number.isInteger(min)||min<10||min>256)throw Error()
 if(typeof pass!=='string'||(reset&&Array.from(pass.trim()).length<min)||pass.length>256){
  console.error('ADMIN_PASSWORD in .env muss '+min+' bis 256 Zeichen lang sein.')
  process.exit(1)
 }
 const file='/data/accounts.sqlite'
 if(!statSync(file).isFile())throw Error()
 const db=new DatabaseSync(file,{readOnly:!reset})
 if(reset)db.exec('BEGIN IMMEDIATE')
 const user=db.prepare("SELECT active,role,salt,digest FROM accounts WHERE name='admin'").get()
 if(!user?.active||user.role!=='admin'){
  console.error('Kein aktives Administratorkonto mit dem Namen admin. Keine Änderung.')
  process.exit(1)
 }
 const hash=salt=>scryptSync(pass,salt,64,{N:131072,r:8,p:1,maxmem:160*1024*1024})
 const same=timingSafeEqual(hash(user.salt),user.digest)
 if(!reset){
  console.log(same?'ADMIN_PASSWORD stimmt mit dem Konto admin überein.':'ADMIN_PASSWORD stimmt NICHT mit dem Konto admin überein.')
 }else if(same){
  db.exec('ROLLBACK')
  console.log('Passwort stimmt bereits überein. Keine Änderung.')
  process.exit(2)
 }else{
  const salt=randomBytes(32).toString('hex')
  db.prepare("UPDATE accounts SET salt=?,digest=? WHERE name='admin'").run(salt,hash(salt))
  db.prepare("DELETE FROM personal_tokens WHERE owner='admin'").run()
  db.exec('COMMIT')
  console.log('Passwort von admin übernommen. Persönliche Tokens von admin widerrufen.')
 }
 db.close()
}catch{
 console.error('Kontendatenbank oder Compose-Konfiguration konnte nicht verarbeitet werden.')
 process.exit(1)
}
JS
)" -- "$mode" || {
    local rc=$?
    if [[ "$rc" == 2 ]]; then return 0; fi
    fail 'Kontoprüfung nicht abgeschlossen.'
  }
  if [[ "$mode" == --reset-admin ]]; then
    docker restart "$service" >/dev/null || fail 'Passwort geändert. Bitte den Container manuell neu starten.'
    printf 'OpenBoard neu gestartet. Bitte mit admin und dem Passwort aus .env anmelden.\n'
  fi
}

fetch_release() {
  archive=$(mktemp)
  trap 'rm -f -- "$archive"' EXIT
  curl -fsSL -o "$archive" https://github.com/Kilowatt-W/openboard-api/releases/download/v0.3.2/OpenBoard-Web.zip
  expected=b6ce79f4e3070149f90972cf279a7755bb62ce8774fa0aaaad41fdd584d86659
  actual=$(sha256sum < "$archive")
  [[ "$actual" == "$expected  -" ]] || fail 'Prüfsumme der ZIP stimmt nicht.'
}

install_updater() {
  if [[ -e update.sh || -L update.sh ]]; then return 0; fi
  (set -C; cat > update.sh <<'UPDATER'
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
UPDATER
  )
  chmod 700 update.sh
}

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
  docker start "$id" >/dev/null
  trap - EXIT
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
)

update_web() {
  [[ -f .env && -f compose.yaml && -f gateway.mjs ]] || fail 'Im OpenBoard-Installationsordner starten.'
  [[ -z "${COMPOSE_FILE:-}" ]] || fail 'Zusätzliche Compose-Dateien bitte manuell aktualisieren.'
  unset COMPOSE_PROJECT_NAME ADMIN_PASSWORD PORT BIND_ADDRESS MIN_PASSWORD_LENGTH
  exec 9>.openboard-maintenance.lock
  flock -n 9 || fail 'Eine Wartung läuft bereits.'
  local current mounts reply
  current=$(docker compose ps -q openboard)
  [[ -n "$current" && "$current" != *$'\n'* ]] || fail 'Genau eine laufende OpenBoard-Instanz erforderlich.'
  mounts=$(docker inspect -f '{{range .Mounts}}{{println .Destination}}{{end}}' "$current")
  [[ "$mounts" == /data ]] || fail 'Zusätzliche Einbindungen gefunden. Bitte manuell aktualisieren.'
  printf 'OpenBoard Web 0.3.2 in %s einspielen und Container neu erstellen?\n' "$PWD"
  printf 'Für das automatische Backup von /data und .env wird der Container kurz gestoppt. Fortfahren? [j/N] '
  IFS= read -r reply || fail 'Keine Bestätigung erhalten.'
  case "$reply" in j|J|ja|Ja|JA) ;; *) fail 'Keine Änderung.' ;; esac
  fetch_release
  previous=$(mktemp)
  web030=$(mktemp)
  web031=$(mktemp)
  trap 'rm -f -- "$archive" "$previous" "$web030" "$web031"' EXIT
  curl -fsSL -o "$web031" https://github.com/Kilowatt-W/openboard-api/releases/download/v0.3.1/OpenBoard-Web.zip
  [[ "$(sha256sum < "$web031")" == '80889cb171463bf5c7bf6389713398b9c8f0d257fa2a00369beed30f8204f729  -' ]] || fail '0.3.1-Prüfsumme stimmt nicht.'
  curl -fsSL -o "$web030" https://github.com/Kilowatt-W/openboard-api/releases/download/v0.3.0/OpenBoard-Web.zip
  [[ "$(sha256sum < "$web030")" == '1ce6d2a77a7c4a4cb1cec4e7b2d94b9db36a414f7f76c97c076d666e8037fb47  -' ]] || fail '0.3.0-Prüfsumme stimmt nicht.'
  curl -fsSL -o "$previous" https://github.com/Kilowatt-W/openboard-api/releases/download/v0.1.0-preview.1/OpenBoard-Web.zip
  [[ "$(sha256sum < "$previous")" == '9d3e515c742b5ba0172fa1a2ca81cd2a34ae6e93e2842f1da9a81054f2c202d1  -' ]] || fail 'Preview-Prüfsumme stimmt nicht.'
  backup_web "$current"
  python3 - "$previous" "$archive" "$web030" "$web031" <<'PY'
from pathlib import Path
from zipfile import ZipFile
from tempfile import mkdtemp, NamedTemporaryFile
import shutil,sys
def norm(b):
    return b.replace(b'\r\n',b'\n')
files='gateway.mjs app.jsx style.css compose.yaml Dockerfile Cargo.toml auth.test.mjs ui.test.cjs'.split()
with ZipFile(sys.argv[1]) as old, ZipFile(sys.argv[2]) as new, ZipFile(sys.argv[3]) as current, ZipFile(sys.argv[4]) as prior:
    changes={}
    restore=Path('restore.sh')
    if restore.is_symlink() or (restore.exists() and norm(restore.read_bytes()) not in (norm(new.read('restore.sh')),norm(prior.read('restore.sh')))):
        sys.exit('Eigene restore.sh gefunden. Bitte vor dem Update umbenennen.')
    for name in files:
        path=Path(name)
        if path.is_symlink() or not path.is_file():
            sys.exit('Fehlende Datei oder Link: '+name)
        source=norm(path.read_bytes())
        legacy=norm(old.read(name))
        updated=norm(new.read(name))
        if source==updated:
            continue
        if name=='compose.yaml':
            source=source.replace(b'127.0.0.1:${PORT:-8090}',b'${BIND_ADDRESS:-127.0.0.1}:${PORT:-8090}')
            legacy=legacy.replace(b'127.0.0.1:${PORT:-8090}',b'${BIND_ADDRESS:-127.0.0.1}:${PORT:-8090}')
        if source!=legacy and source!=norm(current.read(name)) and source!=norm(prior.read(name)):
            sys.exit('Lokale Änderung erkannt. Keine Datei überschrieben: '+name)
        changes[path]=updated
    if changes:
        backup=Path(mkdtemp(prefix='.vor-0.3.2-',dir='.'))
        print('Bisherige Programmdateien:',backup)
        for path in changes:
            shutil.copy2(path,backup/path.name)
        for path,content in changes.items():
            staged=backup/(path.name+'.new')
            staged.write_bytes(content)
            staged.chmod(0o644)
            staged.replace(path)
    if restore.exists() and norm(restore.read_bytes())!=norm(new.read('restore.sh')):
        with NamedTemporaryFile(dir='.',delete=False) as staged:
            staged.write(new.read('restore.sh'))
        Path(staged.name).replace(restore)
    if not restore.exists():
        with restore.open('xb') as f:
            f.write(new.read('restore.sh'))
    restore.chmod(0o700)
PY
  docker compose config --quiet
  docker compose build openboard
  docker compose up -d --wait --no-build openboard
  install_updater
  printf 'OpenBoard Web 0.3.2 gestartet. Bestehende Kontopasswörter bleiben gültig.\n'
}

main() {
  if [[ "${1:-}" == --update ]]; then
    (( $# == 1 )) || fail 'Keine zusätzlichen Argumente angeben.'
    update_web
    return
  fi
  if [[ "${1:-}" == --check-admin || "${1:-}" == --reset-admin ]]; then
    (( $# == 1 )) || fail 'Kein Passwort als Argument übergeben.'
    admin_password "$1"
    return
  fi
  if [[ "${1:-}" == --cleanup ]]; then
    (( $# <= 2 )) || fail 'Aufruf: bash install-openboard.sh --cleanup [Projektname]'
    docker info >/dev/null || fail 'Docker ist nicht erreichbar.'
    endpoint=${DOCKER_HOST:-$(docker context inspect --format '{{.Endpoints.docker.Host}}')}
    [[ "$endpoint" == unix://* ]] || fail 'Bitte direkt auf dem Docker-Host bereinigen.'
    cleanup_project "${2:-openboard-web}"
    return
  fi
  (( $# == 0 )) || fail 'Unbekannte Option.'
  choose_root
  choose_storage
  for cmd in docker curl unzip openssl sha256sum mktemp sed python3; do
    command -v "$cmd" >/dev/null || fail "Programm fehlt: $cmd"
  done
  docker info >/dev/null || fail 'Docker ist nicht erreichbar.'
  docker compose version >/dev/null || fail 'Docker Compose fehlt.'
  unset ADMIN_PASSWORD COMPOSE_FILE PORT BIND_ADDRESS MIN_PASSWORD_LENGTH
  endpoint=${DOCKER_HOST:-$(docker context inspect --format '{{.Endpoints.docker.Host}}')}
  [[ "$endpoint" == unix://* ]] || fail 'Für die lokale Portprüfung bitte direkt auf dem Docker-Host installieren.'
  choose_project

  choose_network
  fetch_release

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
  printf 'ADMIN_PASSWORD=%s\nMIN_PASSWORD_LENGTH=10\n' "$secret" >> .env
  printf 'BIND_ADDRESS=%s\nPORT=%s\n' "$bind" "$port" >> .env
  chmod 600 .env
  chmod 700 restore.sh update.sh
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
  install_updater
  installation_summary
  printf 'Update im Installationsordner: bash update.sh\n'
}

if [[ "$0" == "$BASH_SOURCE" ]]; then
  main "$@"
fi

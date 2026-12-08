#!/usr/bin/env bash
# Upgrade only the original Novaa Docker preview. No Go/Node compilation.
set -Eeuo pipefail
umask 077
die() { printf '%s\n' "$*" >&2; exit 1; }
[[ $EUID -eq 0 ]] || die 'Run with sudo bash.'
for cmd in docker curl python3 tar sha256sum flock; do
  command -v "$cmd" >/dev/null || die "Missing prerequisite: $cmd"
done
exec 9>/run/lock/novaa-beta-install.lock
flock -n 9 || die 'Another Novaa operation is running.'
name=novaa-beta
state=/opt/novaa-beta
old_db="$state/db"
new_db="$state/db-beta2"
revision='75dd737af810ff47d9ff068adfcfd0dd5926fe6e'
image="novaa-beta2:${revision:0:12}"
tag=novaa-beta2
repo='https://github.com/navidagain-cpu/Novaa'
backup=novaa-beta-before-beta2
candidate=novaa-beta2-candidate
case "$(uname -m)" in
  x86_64) arch=amd64 ;;
  aarch64|arm64) arch=arm64 ;;
  *) die 'Only amd64 and arm64 are supported.' ;;
esac
[[ -d "$old_db" && ! -L "$old_db" && -f "$old_db/x-ui.db" && -r "$state/credentials.txt" ]] ||
  die 'Original Novaa preview database/credentials not found.'
[[ ! -e "$new_db" && ! -L "$new_db" ]] || die "$new_db already exists; no data was overwritten."
for n in "$backup" "$candidate"; do
  if docker container inspect "$n" >/dev/null 2>&1; then
    die "Container $n already exists; refusing to overwrite it."
  fi
done
# This preview supports exactly the original installer configuration, not arbitrary
# Docker deployments. Refuse extra mounts, published inbound ports and modified env.
binding=$(docker inspect "$name" | python3 -c '
import json,sys
c=json.load(sys.stdin)[0]
def require(ok,msg):
    if not ok: sys.exit(msg)
require(c["State"]["Running"],"Original container is not running.")
require(c["Config"]["Image"].startswith("novaa-beta:"),"Not the original Novaa beta image.")
mounts=c["Mounts"]
require(len(mounts)==1 and mounts[0]["Type"]=="bind" and mounts[0]["Source"]=="/opt/novaa-beta/db" and mounts[0]["Destination"]=="/etc/x-ui" and mounts[0]["RW"],"Unexpected mounts; manual migration required.")
h=c["HostConfig"]
require(h["NetworkMode"] in ("bridge","default") and not h["Privileged"] and not h.get("CapAdd") and not h.get("Devices"),"Custom networking or privileges; manual migration required.")
require(h["RestartPolicy"]["Name"]=="unless-stopped","Unexpected restart policy.")
ports=h["PortBindings"] or {}
require(set(ports)=={"2053/tcp"} and len(ports["2053/tcp"])==1,"Additional published ports; manual migration required.")
p=ports["2053/tcp"][0]
require(p["HostPort"]=="2053" and p["HostIp"] in ("","0.0.0.0","127.0.0.1"),"Unexpected host binding.")
env=dict(s.split("=",1) for s in c["Config"]["Env"] if "=" in s)
allowed={"XUI_DB_FOLDER":"/etc/x-ui","XUI_PORT":"2053","XUI_ENABLE_FAIL2BAN":"false","XUI_MAIN_FOLDER":"/app","XUI_IN_DOCKER":"true","XUI_DB_TYPE":"","XUI_DB_DSN":""}
for k,v in env.items():
    if k.startswith("XUI_"): require(k in allowed and v==allowed[k],"Custom "+k+"; manual migration required.")
require(env.get("XUI_ENABLE_FAIL2BAN")=="false","Fail2ban enabled; manual migration required.")
print(p["HostIp"])
')
port_spec="${binding:+$binding:}2053:2053"
base_path=$(sed -n 's/^path=//p' "$state/credentials.txt")
[[ "$base_path" =~ ^/[a-zA-Z0-9_-]+/$ ]] || die 'Unexpected saved panel path.'
curl --noproxy '*' -fsS --max-time 8 "http://127.0.0.1:2053$base_path" >/dev/null ||
  die 'Original panel does not pass its HTTP check; no changes made.'
work=$(mktemp -d)
stopped=0
renamed=0
created=0
success=0
cleanup() {
  rc=$?
  trap - EXIT INT TERM
  if [[ $success != 1 ]]; then
    if [[ $created == 1 ]]; then
      docker rm -f "$candidate" >/dev/null 2>&1 || true
      if [[ $renamed == 1 ]]; then docker rm -f "$name" >/dev/null 2>&1 || true; fi
    fi
    if [[ $renamed == 1 ]]; then
      docker rename "$backup" "$name" || printf 'Manual rollback: docker rename %s %s\n' "$backup" "$name" >&2
    fi
    if [[ $stopped == 1 ]]; then
      docker start "$name" >/dev/null || printf 'Manual rollback: docker start %s\n' "$name" >&2
      printf 'Upgrade failed; original database retained. Candidate data, if any, remains at %s.\n' "$new_db" >&2
    fi
  fi
  rm -rf -- "$work"
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
archive="novaa-ubuntu24.04-$arch.tar.gz"
if [[ $# -gt 1 ]]; then die 'Usage: update-novaa-beta2.sh [directory containing archive and checksum]'; fi
if [[ $# == 1 ]]; then
  cp -- "$1/$archive" "$1/$archive.sha256" "$work/"
else
  printf 'Downloading verified-build package for %s...\n' "$arch"
  for f in "$archive" "$archive.sha256"; do
    curl -fL --retry 3 --connect-timeout 20 --max-time 600 -o "$work/$f" "$repo/releases/download/$tag/$f" ||
      die 'Release download failed or is not published yet. Original panel unchanged.'
  done
fi
cd "$work"
sha256sum --strict -c "$archive.sha256"
mkdir unpack
tar --no-same-owner -xzf "$archive" -C unpack
[[ $(cat unpack/x-ui/novaa-source-commit) == "$revision" && -x unpack/x-ui/x-ui ]] ||
  die 'Unexpected package revision or missing executable.'
# Ubuntu-built binary uses glibc. Do NOT copy it into the old Alpine/musl image.
# This builds only a runtime image from the existing executable, not application source.
cat > Dockerfile <<'DOCKER'
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates tzdata curl openssl iproute2 iptables procps libsqlite3-0 libstdc++6 libgcc-s1 && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY unpack/x-ui/ /app/
RUN chmod 755 /app/x-ui && /app/x-ui -v
ENV TZ=Asia/Tehran XUI_IN_DOCKER=true XUI_MAIN_FOLDER=/app XUI_DB_FOLDER=/etc/x-ui XUI_ENABLE_FAIL2BAN=false XUI_DB_TYPE="" XUI_DB_DSN=""
EXPOSE 2053
ENTRYPOINT ["/app/x-ui"]
DOCKER
printf 'Preparing runtime image (no React or Go compilation)...\n'
DOCKER_BUILDKIT=1 docker build -t "$image" .
docker run --rm --entrypoint /app/x-ui "$image" -v
mkdir -m 700 "$new_db"
# Leave original container and original data intact for rollback. Copy data only
# after the original process has stopped to keep SQLite and its WAL consistent.
printf 'Stopping original panel and copying database...\n'
stopped=1
docker stop "$name" >/dev/null
cp -a "$old_db/." "$new_db/"
docker rename "$name" "$backup"
renamed=1
docker create --name "$candidate" --restart unless-stopped \
  -e XUI_PORT=2053 -e XUI_DB_FOLDER=/etc/x-ui -e XUI_ENABLE_FAIL2BAN=false \
  --mount "type=bind,src=$new_db,dst=/etc/x-ui" \
  -p "$port_spec" "$image" >/dev/null
created=1
docker rename "$candidate" "$name"
docker start "$name" >/dev/null
ready=0
for ((i=0;i<60;i++)); do
  if curl --noproxy '*' -fsS --max-time 3 "http://127.0.0.1:2053$base_path" >/dev/null; then
    ready=1
    break
  fi
  sleep 2
done
if [[ $ready != 1 ]]; then
  docker logs --tail 30 "$name" >&2 || true
  die 'New panel failed HTTP readiness check.'
fi
success=1
printf '\nNovaa Beta 2 is running. Existing username, password, URL and port were kept.\n'
printf 'Original container: %s (stopped)\nOriginal database: %s\nNew database: %s\n' "$backup" "$old_db" "$new_db"
printf 'Refresh the browser and clear old cached assets if needed.\n'
printf 'Rollback loses changes made after upgrading unless data is migrated separately.\n'
if [[ "$binding" != 127.0.0.1 ]]; then
  printf 'WARNING: original public HTTP binding preserved. Restrict access to your IP at the provider firewall; HTTP is not encrypted.\n'
fi

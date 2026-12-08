#!/usr/bin/env bash
# Novaa preview installer for a fresh Ubuntu VPS. Builds a pinned source revision.
set -Eeuo pipefail
umask 077
trap 'printf "\nInstallation stopped at line %s. No existing data will be removed.\n" "$LINENO" >&2' ERR

die() { printf '%s\n' "$*" >&2; exit 1; }
[[ $EUID -eq 0 ]] || die 'Run with sudo bash.'
[[ -r /etc/os-release ]] || die 'Cannot identify operating system.'
. /etc/os-release
[[ ${ID:-} == ubuntu ]] || die 'This installer supports Ubuntu only.'
case "$(uname -m)" in x86_64|aarch64) ;; *) die 'Requires amd64 or arm64.' ;; esac
[[ -d /run/systemd/system ]] || die 'Requires a normal Ubuntu systemd VPS.'
command -v flock >/dev/null || die 'flock is required.'
exec 9>/run/lock/novaa-beta-install.lock
flock -n 9 || die 'Another Novaa installer is running.'

repo='https://github.com/navidagain-cpu/Novaa.git'
revision='24d46eb2eef817d659b45a751dd71e1575045b46'
image="novaa-beta:${revision:0:12}"
name=novaa-beta
state=/opt/novaa-beta
host_port=2053

[[ ! -e "$state" && ! -L "$state" ]] || die "$state already exists; refusing to overwrite it."
[[ ! -e /etc/x-ui && ! -e /usr/local/x-ui ]] || die 'Existing x-ui installation detected. Use a fresh VPS.'
if systemctl list-unit-files x-ui.service --no-legend | grep -q '^x-ui.service'; then
  die 'Existing x-ui service detected. Use a fresh VPS.'
fi

packages=()
for cmd in git curl openssl ss; do
  if ! command -v "$cmd" >/dev/null; then
    case "$cmd" in ss) packages+=(iproute2);; *) packages+=("$cmd");; esac
  fi
done
if ! command -v docker >/dev/null; then packages+=(docker.io); fi
if (( ${#packages[@]} )); then
  apt-get update
  DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ca-certificates "${packages[@]}"
fi
systemctl is-active --quiet docker || systemctl start docker
docker info >/dev/null
# Docker's Ubuntu package may omit the CLI plugin required by the Dockerfile.
if ! docker buildx version >/dev/null 2>&1; then
  apt-get update
  if dpkg-query -W -f='${Status}' docker-ce-cli 2>/dev/null | grep -q 'install ok installed'; then
    candidates=(docker-buildx-plugin docker-buildx)
  else
    candidates=(docker-buildx docker-buildx-plugin)
  fi
  for pkg in "${candidates[@]}"; do
    if apt-cache show "$pkg" >/dev/null 2>&1 && apt-get install -y --no-install-recommends "$pkg"; then
      if docker buildx version >/dev/null 2>&1; then break; fi
    fi
  done
fi
docker buildx version >/dev/null 2>&1 || die 'Buildx missing or broken. Install the Buildx package matching your Docker distribution.'
if docker container inspect "$name" >/dev/null 2>&1; then
  die 'Novaa container already exists; refusing to replace it.'
fi
if ss -H -ltn "sport = :$host_port" | grep -q .; then
  die "TCP port $host_port is already in use."
fi

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
git -C "$work" init -q
git -C "$work" remote add origin "$repo"
git -C "$work" fetch --depth 1 origin "$revision"
git -C "$work" checkout -q --detach FETCH_HEAD
[[ $(git -C "$work" rev-parse HEAD) == "$revision" ]] || die 'Source revision mismatch.'
printf 'Building Novaa from %s.\n' "$revision"
build_log=/var/log/novaa-beta-build.log
: > "$build_log"
chmod 600 "$build_log"
if ! DOCKER_BUILDKIT=1 docker build --progress=plain -t "$image" "$work" 2>&1 | tee "$build_log"; then
  printf '\nBuild failed. Complete log: %s\n' "$build_log" >&2
  grep -iE 'error|failed|cannot find|could not|killed|out of memory|enoent|rollup|rolldown' "$build_log" | tail -n 40 >&2 || true
  exit 1
fi

# Keep a separate, persistent SQLite store; never share the original panel DB.
mkdir -m 700 "$state"
mkdir -m 700 "$state/db"
username=novaaadmin
password=$(openssl rand -hex 24)
base_path="/$(openssl rand -hex 12)/"
printf 'username=%s\npassword=%s\npath=%s\nport=%s\n' "$username" "$password" "$base_path" "$host_port" > "$state/credentials.txt"
chmod 600 "$state/credentials.txt"

docker run --rm --entrypoint /app/x-ui \
  -e XUI_DB_FOLDER=/etc/x-ui \
  --mount "type=bind,src=$state/db,dst=/etc/x-ui" \
  "$image" setting -username "$username" -password "$password" \
  -port 2053 -webBasePath "$base_path" -listenIP 0.0.0.0 >/dev/null

docker run -d --name "$name" --restart unless-stopped \
  -e XUI_DB_FOLDER=/etc/x-ui -e XUI_PORT=2053 -e XUI_ENABLE_FAIL2BAN=false \
  --mount "type=bind,src=$state/db,dst=/etc/x-ui" \
  -p "127.0.0.1:$host_port:2053" "$image" >/dev/null

ready=false
for ((i=0;i<60;i++)); do
  if curl --noproxy '*' -fsS --max-time 3 "http://127.0.0.1:$host_port$base_path" >/dev/null; then
    ready=true
    break
  fi
  sleep 2
done
if [[ $ready != true ]]; then
  docker logs --tail 30 "$name" >&2 || true
  die 'Panel did not pass the HTTP readiness check. Data and credentials were retained for diagnosis.'
fi
printf '\nNovaa beta installed. Admin panel is local-only; use an SSH tunnel.\n'
printf 'URL: http://127.0.0.1:%s%s\n' "$host_port" "$base_path"
printf 'Username: %s\nPassword: %s\n' "$username" "$password"
printf 'Credentials file: %s/credentials.txt (root only)\n' "$state"
printf 'This preview exposes no client/inbound ports and is not a production release.\n'

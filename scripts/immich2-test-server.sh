#!/usr/bin/env bash
# The Immich² test server on the Linux worker: Immich v3.4.2 in a podman pod "immich2-test" (server, Postgres,
# Valkey; machine learning left out), listening on 127.0.0.1:2284 like the Mac's Colima one, so the emulator reaches
# it at the same http://10.0.2.2:2284. Its data lives in ~/.local/share/immich2-test-server there, outside the repo.
#   scripts/immich2-test-server.sh up     start it (made the first time: test account, test media, albums)
#   scripts/immich2-test-server.sh down   stop it (its data stays)
# Test account and test media only: test-account.env and media/ are copied once from the Mac's
# ~/.local/share/immich2-test-server. Never dunkelherzmann's own server, nor Gallery Syncher's pod (immich-test, port 2283).
# The first run uploads media/ (with the Mac server's taken dates) and makes the Mac server's albums: "Trip" (test-1, test-2, test-video), "Home/Garden"
# (test-1, test-3) and "trip" (test-4); test-5 and test-6 are in no album.
set -euo pipefail
. "$(dirname "$0")/env.sh"
if [ "$IMMICH2_OS" != Linux ]; then
  echo "immich2-test-server.sh: Linux only (the Mac's runs in Colima: docker-compose in ~/.local/share/immich2-test-server)" >&2
  exit 2
fi
dir="$HOME/.local/share/immich2-test-server"
pod=immich2-test
url=http://127.0.0.1:2284/api
server=ghcr.io/immich-app/immich-server:v3.4.2
postgres=ghcr.io/immich-app/postgres:14-vectorchord0.4.3-pgvectors0.2.0@sha256:bcf63357191b76a916ae5eb93464d65c07511da41e3bf7a8416db519b40b1c23
valkey=docker.io/valkey/valkey:9@sha256:418652cfb58ef879d4978c33553735d7147016032d5aefaa14c828e611eb9dfd

case "${1:-}" in
  down) ! podman pod exists $pod || podman pod stop -t 20 $pod >/dev/null; echo "test server: stopped"; exit 0 ;;
  up) ;;
  *) echo "usage: scripts/immich2-test-server.sh up|down" >&2; exit 2 ;;
esac
for f in test-account.env media/test-1.jpg; do
  [ -e "$dir/$f" ] || { echo "test server: $dir/$f missing: copy it from the Mac's ~/.local/share/immich2-test-server" >&2; exit 1; }
done
set -a
. "$dir/test-account.env"
set +a

if ! podman pod exists $pod; then
  mkdir -p "$dir/library" "$dir/postgres"
  if [ ! -f "$dir/.env" ]; then
    (umask 077; printf 'DB_PASSWORD=%s\nDB_USERNAME=postgres\nDB_DATABASE_NAME=immich\n' "$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')" >"$dir/.env")
  fi
  podman pod create --name $pod -p 127.0.0.1:2284:2283 >/dev/null
  podman run -dq --pod $pod --name immich2_postgres --env-file "$dir/.env" \
    -e POSTGRES_USER=postgres -e POSTGRES_DB=immich -e POSTGRES_INITDB_ARGS=--data-checksums \
    -e "POSTGRES_PASSWORD=$(sed -n 's/^DB_PASSWORD=//p' "$dir/.env")" \
    -v "$dir/postgres:/var/lib/postgresql/data" $postgres >/dev/null
  podman run -dq --pod $pod --name immich2_redis $valkey >/dev/null
  podman run -dq --pod $pod --name immich2_server --env-file "$dir/.env" -e DB_HOSTNAME=127.0.0.1 \
    -e REDIS_HOSTNAME=127.0.0.1 -v "$dir/library:/data" -v /etc/localtime:/etc/localtime:ro $server >/dev/null
else
  podman pod start $pod >/dev/null
fi
for _ in $(seq 1 90); do
  [ "$(curl -s -m 5 $url/server/ping 2>/dev/null)" = '{"res":"pong"}' ] && break
  sleep 2
done
[ "$(curl -s -m 5 $url/server/ping)" = '{"res":"pong"}' ] || { podman logs --tail 10 immich2_server >&2; echo "test server: didn't start" >&2; exit 1; }

# The first time: the test account (the admin) with the test media in the Mac server's albums.
json() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }
if [ "$(curl -s $url/server/config | json 'd["isInitialized"]')" = False ]; then
  body=$(python3 -c 'import json,os; print(json.dumps({"email": os.environ["IMMICH2_TEST_EMAIL"], "password": os.environ["IMMICH2_TEST_PASSWORD"], "name": "Test User"}))')
  curl -sf $url/auth/admin-sign-up -H 'Content-Type: application/json' -d "$body" >/dev/null
  token=$(curl -sf $url/auth/login -H 'Content-Type: application/json' -d "$body" | json 'd["accessToken"]')
  declare -A id
  for f in "$dir"/media/*; do
    # As on the Mac's: test-N.jpg taken 2026-11-0N 10:00 UTC (the files carry no date of their own); the video's
    # own date wins over the one sent.
    case "$(basename "$f")" in
      test-[1-9].jpg) n=$(basename "$f" .jpg); when=2026-11-0${n#test-}T10:00:00.000Z ;;
      *) when=$(date -u -r "$f" +%Y-%m-%dT%H:%M:%S.000Z) ;;
    esac
    id[$(basename "$f")]=$(curl -sf $url/assets -H "Authorization: Bearer $token" -F "assetData=@$f" \
      -F "fileCreatedAt=$when" -F "fileModifiedAt=$when" | json 'd["id"]')
  done
  album() {
    local name=$1 ids
    shift
    ids=$(for a in "$@"; do printf '"%s",' "${id[$a]}"; done)
    curl -sf $url/albums -H "Authorization: Bearer $token" -H 'Content-Type: application/json' \
      -d "{\"albumName\":\"$name\",\"assetIds\":[${ids%,}]}" >/dev/null
  }
  album Trip test-1.jpg test-2.jpg test-video.mp4
  album Home/Garden test-1.jpg test-3.jpg
  album trip test-4.jpg
  # Metadata extraction sets each asset's taken date from the file: wait until it has run for every one (only that
  # queue: with machine learning left out, its queues never empty).
  for _ in $(seq 1 60); do
    [ "$(curl -s $url/jobs -H "Authorization: Bearer $token" | json 'sum(d["metadataExtraction"]["jobCounts"][k] for k in ("active", "waiting", "delayed"))')" = 0 ] && break
    sleep 2
  done
  echo "test server: made (test account, $(ls "$dir/media" | wc -l) test files, 3 albums)"
fi
echo "test server: up on 127.0.0.1:2284 (Immich $(curl -s $url/server/version | json '"%d.%d.%d" % (d["major"], d["minor"], d["patch"])'))"

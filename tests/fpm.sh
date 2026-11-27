#!/bin/sh
# Tests for the fpm variant: valid config, answers FastCGI on port 9000, stops gracefully on SIGQUIT.
set -eu

: "${IMAGE:?IMAGE must be set}"

readonly READY_TIMEOUT_SECONDS=20
readonly STOP_TIMEOUT_SECONDS=10

fail() {
  echo "FAIL (fpm): $*" >&2
  exit 1
}

pass() {
  echo "ok (fpm): $*"
}

docker run --rm "$IMAGE" php-fpm -t > /dev/null 2>&1 || fail "php-fpm -t rejects the configuration"
pass "configuration valid"

# Unique names, so a rerun or a parallel run never collides; always cleaned up.
suffix="$$-$(date +%s)"
network="php-fpm-test-$suffix"
server="php-fpm-test-$suffix"
cleanup() {
  docker rm -f "$server" > /dev/null 2>&1 || true
  docker network rm "$network" > /dev/null 2>&1 || true
}
trap cleanup EXIT

docker network create "$network" > /dev/null
docker run -d --name "$server" --network "$network" "$IMAGE" > /dev/null

# The client runs from the same image as root (apk is still there) with the fcgi package's cgi-fcgi.
ping_once() {
  docker run --rm --user 0 --network "$network" --entrypoint sh "$IMAGE" -c \
    "apk add --no-cache -q fcgi > /dev/null && SCRIPT_NAME=/ping SCRIPT_FILENAME=/ping REQUEST_METHOD=GET cgi-fcgi -bind -connect $server:9000"
}

deadline=$(( $(date +%s) + READY_TIMEOUT_SECONDS ))
answer=""
while [ "$(date +%s)" -lt "$deadline" ]; do
  answer=$(ping_once 2>/dev/null || true)
  case "$answer" in
    *pong*) break ;;
  esac
  sleep 1
done
case "$answer" in
  *pong*) ;;
  *) fail "no pong from /ping within ${READY_TIMEOUT_SECONDS}s; server log: $(docker logs "$server" 2>&1 | tail -5)" ;;
esac
pass "FastCGI /ping answers pong"

docker stop -t "$STOP_TIMEOUT_SECONDS" "$server" > /dev/null
exit_code=$(docker inspect --format '{{ .State.ExitCode }}' "$server")
[ "$exit_code" = 0 ] || fail "php-fpm exited with $exit_code on stop, expected a graceful 0"
pass "stops gracefully on SIGQUIT"

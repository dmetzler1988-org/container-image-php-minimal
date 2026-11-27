#!/bin/sh
# Tests every php-minimal variant must pass. Expects $IMAGE and $IMAGE_KEY.
set -eu

: "${IMAGE:?IMAGE must be set}"
: "${IMAGE_KEY:?IMAGE_KEY must be set}"

readonly EXPECTED_UID=10001
readonly VERSION_LABEL=org.opencontainers.image.version
# PHP's always-on core plus OPcache, which every line must have; 8.5 and later add more always-on modules.
readonly REQUIRED_MODULES="Core date hash json pcre random Reflection SPL standard"

fail() {
  echo "FAIL (common): $*" >&2
  exit 1
}

pass() {
  echo "ok (common): $*"
}

uid=$(docker run --rm "$IMAGE" id -u)
[ "$uid" = "$EXPECTED_UID" ] || fail "runs as uid $uid, expected $EXPECTED_UID"
pass "runs as uid $EXPECTED_UID"

label=$(docker inspect --format "{{ index .Config.Labels \"$VERSION_LABEL\" }}" "$IMAGE")
actual=$(docker run --rm "$IMAGE" php -r 'echo PHP_VERSION;')
[ "$label" = "$actual" ] || fail "label $VERSION_LABEL=$label but php reports $actual"
line=${IMAGE_KEY%-*}
case "$actual" in
  "$line".*) ;;
  *) fail "image key $IMAGE_KEY expects PHP $line.x, got $actual" ;;
esac
pass "PHP $actual matches label and line $line"

modules=$(docker run --rm "$IMAGE" php -m)
for module in $REQUIRED_MODULES; do
  printf '%s\n' "$modules" | grep -qx "$module" || fail "module $module missing"
done
printf '%s\n' "$modules" | grep -qx 'Zend OPcache' || fail "OPcache is not loaded"
pass "core modules and OPcache present"

docker run --rm "$IMAGE" php -r 'exit(ini_get("opcache.enable") === "1" ? 0 : 1);' || fail "opcache.enable is not 1"
pass "OPcache enabled for web requests"

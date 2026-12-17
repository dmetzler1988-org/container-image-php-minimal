#!/bin/sh
# Tests every php-minimal variant must pass. Expects $IMAGE and $IMAGE_KEY.
set -eu

: "${IMAGE:?IMAGE must be set}"
: "${IMAGE_KEY:?IMAGE_KEY must be set}"

readonly EXPECTED_UID=10001
readonly VERSION_LABEL=org.opencontainers.image.version
readonly BASE_NAME_LABEL=org.opencontainers.image.base.name
readonly BASE_DIGEST_LABEL=org.opencontainers.image.base.digest
# What the Dockerfile puts into the base labels when no build arg is given.
readonly UNSET_LABEL=unknown
# PHP's always-on core plus OPcache, which is built in from 8.5 on.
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

# CI passes the base image as build args. A local build keeps "unknown" and skips this check; in CI
# (GitHub Actions sets CI=true) "unknown" means the build args never arrived.
base_name=$(docker inspect --format "{{ index .Config.Labels \"$BASE_NAME_LABEL\" }}" "$IMAGE")
base_digest=$(docker inspect --format "{{ index .Config.Labels \"$BASE_DIGEST_LABEL\" }}" "$IMAGE")
alpine_release=$(docker run --rm "$IMAGE" cat /etc/alpine-release)
if [ "$base_name" = "$UNSET_LABEL" ] && [ "$base_digest" = "$UNSET_LABEL" ] && [ "${CI:-}" != true ]; then
  pass "base image labels not set (local build), check skipped"
else
  printf '%s\n' "$base_digest" | grep -Eq '^sha256:[0-9a-f]{64}$' \
    || fail "label $BASE_DIGEST_LABEL=$base_digest is not a sha256 digest"
  # The base tag is the full Alpine version (alpine-minimal) or its minor version (images built on it).
  base_tag=${base_name##*:}
  case "$alpine_release" in
    "$base_tag" | "$base_tag".*) ;;
    *) fail "label $BASE_NAME_LABEL=$base_name but /etc/alpine-release is $alpine_release" ;;
  esac
  pass "base image labels set and matching Alpine $alpine_release"
fi

modules=$(docker run --rm "$IMAGE" php -m)
for module in $REQUIRED_MODULES; do
  printf '%s\n' "$modules" | grep -qx "$module" || fail "module $module missing"
done
printf '%s\n' "$modules" | grep -qx 'Zend OPcache' || fail "OPcache is not loaded"
pass "core modules and OPcache present"

docker run --rm "$IMAGE" php -r 'exit(ini_get("opcache.enable") === "1" ? 0 : 1);' || fail "opcache.enable is not 1"
pass "OPcache enabled for web requests"

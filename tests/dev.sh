#!/bin/sh
# Tests for the dev variant: php-ext-install builds dependent bundled extensions and stages them; PIE runs.
set -eu

: "${IMAGE:?IMAGE must be set}"

fail() {
  echo "FAIL (dev): $*" >&2
  exit 1
}

pass() {
  echo "ok (dev): $*"
}

if docker run --rm "$IMAGE" php-ext-install ctype > /dev/null 2>&1; then
  fail "php-ext-install ran as non-root, expected a refusal"
fi
pass "php-ext-install refuses non-root"

# pdo_sqlite builds on pdo's headers, so this also proves that the first install lands in the real prefix.
docker run --rm --user 0 --entrypoint sh "$IMAGE" -eu -c '
  apk add --no-cache -q sqlite-dev > /dev/null
  php-ext-install pdo pdo_sqlite > /dev/null
  php -m | grep -qx pdo_sqlite
  php -r "new PDO(\"sqlite::memory:\");"
  extension_dir=$(php-config --extension-dir)
  test -f "/opt/php-ext$extension_dir/pdo.so"
  test -f "/opt/php-ext$extension_dir/pdo_sqlite.so"
  grep -qx "extension=pdo_sqlite" /opt/php-ext/usr/local/etc/php/conf.d/ext-pdo_sqlite.ini
' || fail "php-ext-install pdo pdo_sqlite did not build, load or stage both extensions"
pass "php-ext-install builds pdo + pdo_sqlite, loads and stages them"

if docker run --rm --user 0 "$IMAGE" php-ext-install opcache > /dev/null 2>&1; then
  fail "php-ext-install opcache should be refused"
fi
pass "php-ext-install refuses opcache"

docker run --rm "$IMAGE" pie --version > /dev/null || fail "pie does not run"
docker run --rm "$IMAGE" sh -c 'command -v phpize && command -v php-config && test -d /usr/src/php/ext' > /dev/null \
  || fail "phpize, php-config or the PHP source is missing"
pass "pie, phpize, php-config and PHP source present"

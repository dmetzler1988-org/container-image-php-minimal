#!/bin/sh
# Tests for the cli variant: bare PHP, no FPM, nothing to build extensions with.
set -eu

: "${IMAGE:?IMAGE must be set}"

# Extensions that --disable-all must keep out; an app adds them through the dev image.
readonly ABSENT_MODULES="pdo mbstring openssl ctype curl intl"

fail() {
  echo "FAIL (cli): $*" >&2
  exit 1
}

pass() {
  echo "ok (cli): $*"
}

modules=$(docker run --rm "$IMAGE" php -m)
for module in $ABSENT_MODULES; do
  if printf '%s\n' "$modules" | grep -qix "$module"; then
    fail "module $module is present in a bare image"
  fi
done
pass "bare: none of $ABSENT_MODULES"

if docker run --rm "$IMAGE" sh -c 'command -v php-fpm || command -v phpize || command -v php-config || command -v gcc' > /dev/null 2>&1; then
  fail "php-fpm, phpize, php-config or a compiler is present"
fi
pass "no php-fpm, no build tools"

[ "$(docker run --rm "$IMAGE" php -r 'echo php_ini_loaded_file();')" = /usr/local/etc/php/php.ini ] || fail "php.ini not loaded"
pass "production php.ini loaded"

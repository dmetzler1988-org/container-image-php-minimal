# syntax=docker/dockerfile:1

# PHP built from php.net source on alpine-minimal, bare (--disable-all), verified with GPG.
#
# Targets:
#   cli  PHP command line, no extensions beyond PHP's always-on core and OPcache.
#   fpm  php-fpm on port 9000 plus the php CLI.
#   dev  Build stage for apps: PHP source, phpize, compiler, php-ext-install and PIE.
#
# CI passes the version and the base digest (see images.json and .github/workflows/ci.yaml). The base tag has no
# digest here on purpose: CI pins it with --build-context.

FROM ghcr.io/dmetzler1988-org/alpine-minimal:3.24 AS base

# ---------------------------------------------------------------------------------------------------------
FROM base AS source

ARG PHP_VERSION
# php.net's keyring of all release managers. A changed keyring (a new release manager) fails the build until this
# hash is updated after checking https://www.php.net/gpg-keys.php
ARG PHP_KEYRING_SHA256=43fcb3eaf65536cb0833c229b492c70cfad8562138164dd13673e08925d6c56c

USER root
RUN apk add --no-cache curl gnupg xz
WORKDIR /src
RUN set -eu \
 && : "${PHP_VERSION:?build arg PHP_VERSION is required}" \
 && base_url=https://www.php.net/distributions \
 && tarball="php-${PHP_VERSION}.tar.xz" \
 && curl -fsS --retry 3 --connect-timeout 10 --max-time 60 -o php-keyring.gpg "$base_url/php-keyring.gpg" \
 && echo "${PHP_KEYRING_SHA256}  php-keyring.gpg" | sha256sum -c - \
 && curl -fsS --retry 3 --connect-timeout 10 --max-time 300 -o "$tarball" "$base_url/$tarball" \
 && curl -fsS --retry 3 --connect-timeout 10 --max-time 60 -o "$tarball.asc" "$base_url/$tarball.asc" \
 # gpgv only verifies and never starts gpg-agent. gpg --import did, and the agent left running in the background
 # made this step fail ("rm: can't remove S.gpg-agent.extra") or hang. The keyring is ASCII-armored, so it is
 # dearmored first (a plain filter, no agent either).
 && gpg --batch --dearmor --output php-keyring.kbx php-keyring.gpg \
 && gpgv --keyring ./php-keyring.kbx "$tarball.asc" "$tarball" \
 && mkdir -p /usr/src/php \
 && tar -xJf "$tarball" -C /usr/src/php --strip-components=1

# ---------------------------------------------------------------------------------------------------------
FROM base AS build

ARG PHP_VERSION

USER root
RUN apk add --no-cache build-base linux-headers pax-utils
COPY --from=source /usr/src/php /usr/src/php-build
WORKDIR /usr/src/php-build
RUN set -eu \
 # 8.3 and 8.4 offer an OPcache switch, which --disable-all turns off; from 8.5 OPcache is always built in and
 # the option no longer exists (passing it would fail with --enable-option-checking=fatal).
 && opcache="" \
 # Match the exact option: --disable-opcache-jit exists on every line and must not count.
 && if ./configure --help | grep -Eq -- '--(enable|disable)-opcache[[:space:]]'; then opcache="--enable-opcache"; fi \
 # shellcheck disable=SC2086 # opcache holds zero or one flag
 && ./configure \
      --build="$(gcc -dumpmachine)" \
      --prefix=/usr/local \
      --with-config-file-path=/usr/local/etc/php \
      --with-config-file-scan-dir=/usr/local/etc/php/conf.d \
      --disable-all \
      --enable-cli \
      --enable-fpm \
      --disable-cgi \
      --disable-phpdbg \
      --enable-option-checking=fatal \
      $opcache \
 && make -j"$(nproc)" \
 && make install \
 && test "$(/usr/local/bin/php -r 'echo PHP_VERSION;')" = "$PHP_VERSION" \
 && mkdir -p /usr/local/etc/php/conf.d \
 && cp php.ini-production /usr/local/etc/php/php.ini \
 && extension_dir=$(/usr/local/bin/php-config --extension-dir) \
 && if [ -f "$extension_dir/opcache.so" ]; then \
      echo 'zend_extension=opcache' > /usr/local/etc/php/conf.d/opcache.ini; \
    fi \
 && rm -rf /usr/local/php/man /usr/local/etc/php-fpm.conf.default /usr/local/etc/php-fpm.d \
 # Strip ELF files only (scanelf lists them), so scripts never reach strip.
 && scanelf --recursive --nobanner --format '%F' /usr/local | xargs -r strip --strip-unneeded \
 # Shared libraries PHP needs from Alpine, as "so:" names apk resolves on both architectures.
 && scanelf --needed --nobanner --format '%n#p' --recursive /usr/local \
      | tr ',' '\n' | sort -u \
      | awk 'system("[ -e /usr/local/lib/" $1 " ]") == 0 { next } { print "so:" $1 }' \
      > /usr/local/.rundeps

# ---------------------------------------------------------------------------------------------------------
FROM base AS runtime-base

ARG PHP_VERSION
ARG ALPINE_MINIMAL_IMAGE=unknown
ARG ALPINE_MINIMAL_DIGEST=unknown

LABEL org.opencontainers.image.source="https://github.com/dmetzler1988-org/container-image-php-minimal" \
      org.opencontainers.image.version="${PHP_VERSION}" \
      org.opencontainers.image.base.name="${ALPINE_MINIMAL_IMAGE}" \
      org.opencontainers.image.base.digest="${ALPINE_MINIMAL_DIGEST}"

USER root
COPY --from=build /usr/local /usr/local
RUN set -eu \
 && apk add --no-cache $(cat /usr/local/.rundeps) \
 && rm /usr/local/.rundeps \
 # Runtime only: nothing to build extensions with.
 && rm -rf /usr/local/include /usr/local/lib/php/build /usr/local/bin/phpize /usr/local/bin/php-config

# ---------------------------------------------------------------------------------------------------------
FROM runtime-base AS cli

LABEL org.opencontainers.image.title="php-minimal-cli" \
      org.opencontainers.image.description="Bare PHP CLI built from source on alpine-minimal, runs as non-root user 10001."

RUN rm /usr/local/sbin/php-fpm
USER 10001
CMD ["php", "-a"]

# ---------------------------------------------------------------------------------------------------------
FROM runtime-base AS fpm

LABEL org.opencontainers.image.title="php-minimal-fpm" \
      org.opencontainers.image.description="Bare PHP-FPM built from source on alpine-minimal, listens on 9000, runs as non-root user 10001."

COPY rootfs/usr/local/etc/php-fpm.conf /usr/local/etc/php-fpm.conf
COPY rootfs/usr/local/etc/php-fpm.d/www.conf /usr/local/etc/php-fpm.d/www.conf
USER 10001
EXPOSE 9000
# php-fpm finishes running requests on SIGQUIT; SIGTERM would kill them.
STOPSIGNAL SIGQUIT
CMD ["php-fpm"]

# ---------------------------------------------------------------------------------------------------------
FROM base AS dev

ARG PHP_VERSION
ARG ALPINE_MINIMAL_IMAGE=unknown
ARG ALPINE_MINIMAL_DIGEST=unknown
ARG TARGETARCH
ARG PIE_VERSION=1.6.1
ARG PIE_SHA256_AMD64=921788d172c04ab08210f12ddd93c4658499f8dd1e562a0f5d7e77db5553ee5c
ARG PIE_SHA256_ARM64=b5774a69df1faa402de3d9b3313e2279c0c4171667d9301de3e7166784072418

LABEL org.opencontainers.image.title="php-minimal-dev" \
      org.opencontainers.image.description="PHP built from source on alpine-minimal, with source, phpize, compiler, php-ext-install and PIE for building app extensions." \
      org.opencontainers.image.source="https://github.com/dmetzler1988-org/container-image-php-minimal" \
      org.opencontainers.image.version="${PHP_VERSION}" \
      org.opencontainers.image.base.name="${ALPINE_MINIMAL_IMAGE}" \
      org.opencontainers.image.base.digest="${ALPINE_MINIMAL_DIGEST}"

USER root
COPY --from=build /usr/local /usr/local
# The clean source tree, without the build's object files.
COPY --from=source /usr/src/php /usr/src/php
COPY --chmod=0755 rootfs/usr/local/bin/php-ext-install /usr/local/bin/php-ext-install
RUN set -eu \
 && apk add --no-cache $(cat /usr/local/.rundeps) autoconf build-base curl linux-headers pkgconf re2c \
 && rm /usr/local/.rundeps \
 && case "$TARGETARCH" in \
      amd64) pie_asset=pie-Linux-X64; pie_sha256="$PIE_SHA256_AMD64" ;; \
      arm64) pie_asset=pie-Linux-ARM64; pie_sha256="$PIE_SHA256_ARM64" ;; \
      *) echo "No PIE binary pinned for architecture '$TARGETARCH'" >&2; exit 1 ;; \
    esac \
 && curl -fsSL --retry 3 --connect-timeout 10 --max-time 300 -o /usr/local/bin/pie \
      "https://github.com/php/pie/releases/download/${PIE_VERSION}/${pie_asset}" \
 && echo "${pie_sha256}  /usr/local/bin/pie" | sha256sum -c - \
 && chmod 0755 /usr/local/bin/pie \
 && mkdir -p /opt/php-ext
USER 10001
CMD ["php", "-a"]

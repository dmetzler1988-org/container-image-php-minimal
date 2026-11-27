# php-minimal

Bare PHP images, built from php.net source on
[alpine-minimal](https://github.com/dmetzler1988-org/container-image-alpine-minimal). New PHP patch releases are
checked hourly and built the same hour, without waiting for Alpine's packages.

- PHP 8.6, 8.5, 8.4 and 8.3, each as **cli**, **fpm** and **dev** image
- Bare: built with `--disable-all`, so only PHP's always-on core and OPcache are in. Apps add exactly the
  extensions they need through the dev image
- The php.net tarball is verified with GPG against php.net's release manager keyring before it is built
- Runs as the non-root user `app`, UID/GID `10001`
- Built for `linux/amd64` and `linux/arm64`, signed with cosign, with an SBOM and a vulnerability report attached
- Rebuilt daily on the newest alpine-minimal, so base and library fixes arrive without anyone touching the repo

| Variant | Contains | Use |
|---|---|---|
| cli | `php`, production `php.ini`, OPcache | scripts, workers, CLI tools |
| fpm | `php-fpm` on port 9000 plus `php` | web apps behind nginx or another FastCGI proxy |
| dev | everything plus PHP source, `phpize`, compiler, `php-ext-install`, PIE | build stage for extensions |

## Tags

For release 1.4.2 with PHP 8.6.0:

| Tags | Image |
|---|---|
| `8.6.0-cli`, `8.6-cli`, `8-cli`, `latest` | 8.6 cli |
| `8.6.0-fpm`, `8.6-fpm`, `8-fpm` | 8.6 fpm |
| `8.6.0-dev`, `8.6-dev`, `8-dev` | 8.6 dev |
| `8.5.13-cli`, `8.5-cli`, … | the same for 8.5, 8.4 and 8.3, without the `8-*` tags |
| `8.6.0-fpm-1.4.2`, … | one specific release per image; never moves. Use it to roll back |

The moving tags work like `latest`: a new build re-points them. Pin them by digest and let your update bot
(Dependabot or Renovate) bump the digest.

## Adding extensions

Build them in the dev image, copy only the result into the runtime image:

```Dockerfile
FROM ghcr.io/dmetzler1988-org/php-minimal:8.6-dev@sha256:<digest> AS ext
USER root
RUN apk add --no-cache libpq-dev icu-dev \
 && php-ext-install pdo pdo_pgsql intl \
 && php-ext-install --pie phpredis/phpredis

FROM ghcr.io/dmetzler1988-org/php-minimal:8.6-fpm@sha256:<digest>
USER root
COPY --from=ext /opt/php-ext/ /
RUN apk add --no-cache libpq icu-libs && /usr/local/sbin/finalize
USER 10001
COPY --chown=10001:10001 app/ /var/www/app/
```

- `php-ext-install EXT...` builds bundled extensions from the PHP source. Order matters: `pdo` before
  `pdo_pgsql`. Pass configure flags with `--configure EXT="--with-…"`.
- `php-ext-install --pie PACKAGE...` installs PECL extensions with [PIE](https://github.com/php/pie).
- Both need root (`USER root`). Each extension is installed into the dev image and copied, with its ini, into
  `/opt/php-ext`. The runtime image takes that folder as it is.
- Extensions link against Alpine libraries (e.g. `libpq`): install the runtime packages in the runtime stage,
  then remove the package manager with alpine-minimal's `finalize`.

## php-fpm

- Listens on `9000`, logs to the container's stderr, keeps environment variables for the workers
  (`clear_env = no`).
- `/ping` answers `pong` over FastCGI, usable as a liveness check.
- Stops gracefully on `SIGQUIT` (the image's stop signal), so running requests finish.
- Override the pool by adding files to `/usr/local/etc/php-fpm.d/`, PHP settings by adding ini files to
  `/usr/local/etc/php/conf.d/`.

## Releases

Every release has a SemVer version and a [GitHub Release](../../releases) listing each image's PHP version, tags
and digest. `versions.lock` records the last release; the pipeline writes it, never edit it by hand.

| Change since the last release | Level |
|---|---|
| An image removed (e.g. a PHP line at end of life) | major |
| An image added (e.g. a new PHP line), or a new Alpine minor version | minor |
| A PHP patch release, a new alpine-minimal build, updated packages, or changes to `Dockerfile`, `images.json` or `rootfs/` | patch |
| Nothing | no release |

The build, test, release and signing steps live in
[dmetzler1988-org/container-workflows](https://github.com/dmetzler1988-org/container-workflows).

## Adding a PHP line

Add its cli, fpm and dev entries to `images.json` and move `majorTag` and `latest` to the newest line. If php.net
adds a new release manager key, the build stops at the keyring check; update `PHP_KEYRING_SHA256` in the
`Dockerfile` after checking <https://www.php.net/gpg-keys.php>.

## Local build and tests

```shell
docker build --target fpm --build-arg PHP_VERSION=8.6.0 -t php-minimal:fpm .
IMAGE=php-minimal:fpm IMAGE_KEY=8.6-fpm tests/run.sh
```

## License

This application is free software: you can redistribute it and/or modify it under the terms of
the [GNU Affero General Public License v3](https://www.gnu.org/licenses/agpl-3.0.txt).

## Copyright

Copyright (c) 2026 [dmetzler1988](https://github.com/dmetzler1988)

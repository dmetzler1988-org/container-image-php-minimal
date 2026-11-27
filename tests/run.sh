#!/bin/sh
# Test entry point for the shared build and release workflows.
# Expects the image reference in $IMAGE and its key from images.json in $IMAGE_KEY (e.g. 8.6-cli).
set -eu

: "${IMAGE:?IMAGE must be set to the image under test}"
: "${IMAGE_KEY:?IMAGE_KEY must be set, e.g. 8.6-cli}"

tests_dir=$(dirname "$0")
sh "$tests_dir/common.sh"
case "$IMAGE_KEY" in
  *-cli) sh "$tests_dir/cli.sh" ;;
  *-fpm) sh "$tests_dir/fpm.sh" ;;
  *-dev) sh "$tests_dir/dev.sh" ;;
  *)
    echo "FAIL: unknown variant in IMAGE_KEY '$IMAGE_KEY'" >&2
    exit 1
    ;;
esac
echo "all tests passed for $IMAGE ($IMAGE_KEY)"

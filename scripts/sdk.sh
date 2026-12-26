#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
exec sudo "$PWD/sdk/sdks/sfossdk/sdk-chroot" -m root env \
    ANDROID_ROOT="/parentroot$PWD/android" DEVICE=amber HABUILD_DEVICE=Amber \
    VENDOR=yandex PORT_ARCH=aarch64 RELEASE=5.1.0.11 \
    bash -c 'cd "$ANDROID_ROOT"; if (($#)); then exec "$@"; else exec bash -i; fi' bash "$@"

#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
test -f android/build/envsetup.sh
test -d android/packages/resources/devicesettings/res
# Lineage's manifest still links Android.mk after WebView moved to os_pickup.mk.
webview=android/external/chromium-webview/Android.mk
if [[ ! -e $webview && $(readlink "$webview") == patches/Android.mk ]]; then
    unlink "$webview"
fi
mkdir -p ccache
test -x clang-r416183b1/bin/clang
docker run --rm -i --ulimit nofile=65536:65536 \
    -v "$PWD/android:/sf/android" -v "$PWD/ccache:/ccache" \
    -v "$PWD/clang-r416183b1:/sf/clang-r416183b1:ro" \
    -w /sf/android los18-build bash -se <<'BUILD'
source build/envsetup.sh
breakfast Amber
test "$(get_build_var TARGET_DEVICE)" = Amber
make -j10 PORT_ARCH=aarch64 TARGET_KERNEL_CLANG_PATH=/sf/clang-r416183b1 hybris-hal droidmedia signapk libcameraservice
BUILD

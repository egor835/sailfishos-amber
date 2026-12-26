#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mounts=()
case ${1:-11} in
    11) ;;
    12|amber05|amber06|amber07|reference|v7|v7b|v8|v8b)
        if [[ ! -x clang-r416183b1/bin/clang ]]; then
            mkdir -p clang-r416183b1
            tar xzf clang-r416183b1.tar.gz -C clang-r416183b1
        fi
        if [[ $1 != 12 && $1 != amber0[567] ]]; then
            mkdir -p "kernel-$1"
            git -C android/kernel/yandex/sdm660 show HEAD:init/initramfs.c > "kernel-$1/initramfs.c"
            mounts=(-v "$PWD/kernel-$1/initramfs.c:/sf/android/kernel/yandex/sdm660/init/initramfs.c:ro")
        fi
        ;;
    *) exit 2 ;;
esac
docker run --rm -i -e CLANG_MAJOR="${1:-11}" -v "$PWD:/sf" "${mounts[@]}" -w /sf/android los18-build bash -se <<'BUILD'
set -uo pipefail
clang=$PWD/prebuilts/clang/host/linux-x86/clang-r383902b1
out=/sf/kernel-out
if [[ $CLANG_MAJOR != 11 ]]; then
    clang=/sf/clang-r416183b1
    out=/sf/kernel-out-12
fi
if [[ $CLANG_MAJOR == reference || $CLANG_MAJOR == v* || $CLANG_MAJOR == amber0[567] ]]; then out=/sf/kernel-$CLANG_MAJOR; fi
"$clang/bin/clang" --version
gcc=$PWD/prebuilts/gcc/linux-x86
arm=$gcc/arm/arm-linux-androideabi-4.9/bin/arm-linux-androidkernel-
export PATH="$clang/bin:$PATH"
export LD_LIBRARY_PATH="$clang/lib64"
args=(-C kernel/yandex/sdm660 O="$out" ARCH=arm64 CC=clang
      CLANG_TRIPLE=aarch64-linux-gnu-
      CROSS_COMPILE="$gcc/aarch64/aarch64-linux-android-4.9/bin/aarch64-linux-android-"
      CROSS_COMPILE_ARM32="$arm" CROSS_COMPILE_COMPAT="$arm")
if [[ $CLANG_MAJOR == reference ]]; then
    gzip -dc /sf/logs/lineage11.config.gz > "$out/.config"
    make "${args[@]}" olddefconfig
    gzip -dc /sf/logs/lineage11.config.gz | cmp - "$out/.config"
elif [[ $CLANG_MAJOR == v* ]]; then
    cp /sf/kernel-out-12/.config "$out/.config"
    config=(kernel/yandex/sdm660/scripts/config --file "$out/.config")
    case $CLANG_MAJOR in
        v7) "${config[@]}" -d VT_CONSOLE ;;
        v7b) "${config[@]}" -d VT -d UTS_NS -d IPC_NS -d PID_NS -d SYSVIPC -d CGROUP_PIDS -d CGROUP_DEVICE ;;
        v8) "${config[@]}" -d VT ;;
        v8b) "${config[@]}" -d VT_CONSOLE -d CGROUP_PIDS -d CGROUP_DEVICE ;;
    esac
    make "${args[@]}" olddefconfig
    perl hybris/mer-kernel-check/mer_verify_kernel_config "$out/.config" > "/sf/logs/kernel-check-$CLANG_MAJOR.log" || [[ $CLANG_MAJOR == v7b || $CLANG_MAJOR == v8 ]]
else
    make "${args[@]}" sailfish_Amber_defconfig
    if [[ $CLANG_MAJOR == amber0[67] ]]; then
        # Separate Binder contexts for Waydroid on pre-binderfs kernels.
        kernel/yandex/sdm660/scripts/config --file "$out/.config" \
            -e VETH -e OVERLAY_FS \
            --set-str ANDROID_BINDER_DEVICES 'binder,hwbinder,vndbinder,anbox-binder,anbox-hwbinder,anbox-vndbinder'
        if [[ $CLANG_MAJOR == amber07 ]]; then
            kernel/yandex/sdm660/scripts/config --file "$out/.config" \
                -e NETFILTER_XT_TARGET_CHECKSUM -e DEVPTS_MULTIPLE_INSTANCES
        fi
        make "${args[@]}" olddefconfig
        grep -qx CONFIG_VETH=y "$out/.config"
        grep -qx CONFIG_OVERLAY_FS=y "$out/.config"
        if [[ $CLANG_MAJOR == amber07 ]]; then
            grep -qx CONFIG_NETFILTER_XT_TARGET_CHECKSUM=y "$out/.config"
            grep -qx CONFIG_DEVPTS_MULTIPLE_INSTANCES=y "$out/.config"
        fi
        grep -qx 'CONFIG_ANDROID_BINDER_DEVICES="binder,hwbinder,vndbinder,anbox-binder,anbox-hwbinder,anbox-vndbinder"' "$out/.config"
    fi
    AMBER_NO_VT=1 perl hybris/mer-kernel-check/mer_verify_kernel_config "$out/.config" | tee "/sf/logs/kernel-check-$CLANG_MAJOR.log"
fi
make -j10 "${args[@]}" Image.gz-dtb
if [[ $CLANG_MAJOR == amber0[567] ]]; then
    make -j10 "${args[@]}" modules
    make "${args[@]}" INSTALL_MOD_PATH="$out/stage" INSTALL_MOD_STRIP=1 modules_install
fi
BUILD

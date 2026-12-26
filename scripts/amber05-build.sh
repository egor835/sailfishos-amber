#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=$PWD/android/out/target/product/Amber
build=${1:-amber05}
case "$build" in
    amber05) vendor=yandex release=5.1.0.11 ;;
    amber06|amber07) vendor=yandex52 release=5.2.0.23 ;;
    *) exit 2 ;;
esac
k=$PWD/kernel-$build
stage=$k/stage/lib/modules/$(cat "$k/include/config/kernel.release")
test -s "$k/arch/arm64/boot/Image.gz-dtb"
test -s "$stage/modules.order"
test -s "$k/modules.builtin"
test -n "$(find "$stage/kernel" -name '*.ko' -print -quit)"
mkdir -p images
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 - "$out" "$k" "$tmp" <<'PY'
from pathlib import Path
import subprocess, sys, shlex, hashlib
out, k, tmp = map(Path, sys.argv[1:])
base = out / 'hybris-boot.img'
assert base.read_bytes()[:8] == b'ANDROID!'
args = shlex.split(subprocess.check_output(['unpack_bootimg','--boot_img',base,'--out',tmp,'--format=mkbootimg'],text=True))
args[args.index('--kernel')+1] = str(k/'arch/arm64/boot/Image.gz-dtb')
subprocess.run(['mkbootimg',*args,'--output',tmp/'unsigned.img'],check=True)
PY
key=android/build/make/target/product/security/verity
bash scripts/boot-signer.sh /boot "$tmp/unsigned.img" "$key.pk8" "$key.x509.pem" "images/$build-boot.img"
bash scripts/boot-signer.sh -verify "images/$build-boot.img" -certificate "$key.x509.pem"
cp "$tmp/ramdisk" "images/$build-initrd.gz"
# Expose the separately compiled kernel and its matching modules to mb2 only.
# Keep the original Android build tree and its module signing key intact.
sudo unshare -m --propagation private bash -se -- "$out" "$k" "$stage" "$USER" "$build" "$vendor" "$release" <<'NS'
out=$1 k=$2 stage=$3
mount --bind "$k/arch/arm64/boot/Image.gz-dtb" "$out/kernel"
mount --bind "$PWD/images/$5-boot.img" "$out/hybris-boot.img"
mount --bind "$stage/kernel" "$out/vendor/lib/modules"
mount --bind "$k" "$out/obj/KERNEL_OBJ"
exec sudo -u "$4" bash scripts/sdk.sh env VENDOR="$6" RELEASE="$7" EXTRA_NAME="-$5" rpm/dhd/helpers/build_packages.sh -o -d
NS
repo=android/droid-local-repo/amber
boot=$(printf '%s\n' "$repo"/droid-hal-amber-img-boot-[0-9]*.aarch64.rpm | sort -V | tail -1)
media=$(printf '%s\n' "$repo"/droidmedia-[0-9]*.aarch64.rpm | sort -V | tail -1)
test "$boot" -nt "images/$build-boot.img"
bsdtar xOf "$boot" ./boot/hybris-boot.img | cmp "images/$build-boot.img" -
bsdtar xOf "$media" ./usr/libexec/droid-hybris/system/lib64/libdroidmedia.so > "$tmp/media.so"
# RPM reorders .gnu_debugdata and .shstrtab. Compare through the last
# loadable segment, skipping only the ELF64 e_shstrndx field.
src=$out/system/lib64/libdroidmedia.so
read -r off len < <(LC_ALL=C readelf -lW "$src" | awk '$1=="LOAD"{o=$2;l=$5} END{print o,l}')
test "$((off+len))" -gt 64
cmp -n 62 "$src" "$tmp/media.so"
cmp -i 64 -n "$((off+len-64))" "$src" "$tmp/media.so"
bsdtar xf "${boot/img-boot/kernel-modules}" -C "$tmp" ./lib/modules
while read -r mod; do
    cmp "$mod" "$tmp/lib/modules/${stage##*/}/${mod##*/}"
done < <(find "$stage/kernel" -name '*.ko')
bash scripts/sdk.sh env VENDOR="$vendor" RELEASE="$release" EXTRA_NAME="-$build" rpm/dhd/helpers/build_packages.sh -o -i

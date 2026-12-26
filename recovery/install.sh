#!/bin/sh
set -eu
out=/proc/self/fd/$1
zip=$2
work=$3
bb=$work/busybox
ui() { echo "ui_print $*" > "$out"; }
fail() { ui "$*"; exit 1; }
progress() { echo "set_progress $1" > "$out"; }
partition() {
    dev=/dev/block/mmcblk0p$2
    [ -b "$dev" ] && [ "$(readlink -f "/dev/block/bootdevice/by-name/$1")" = "$dev" ] &&
        grep -qx "PARTNAME=$1" "/sys/class/block/mmcblk0p$2/uevent" ||
        fail "Unexpected partition layout: $1"
    [ "$(blockdev --getsize64 "$dev")" = "$3" ] || fail "Wrong $1 size"
    if "$bb" awk -v id="$(cat "/sys/class/block/mmcblk0p$2/dev")" \
        '$3==id {found=1} END {exit !found}' /proc/self/mountinfo; then
        fail "$1 is mounted. Unmount System and Vendor in Recovery, then retry."
    fi
}
digest() {
    result=$("$bb" sha256sum "$1") || return 1
    echo "${result%% *}"
}
check() {
    [ "$(digest "$1")" = "$2" ] || fail "SHA-256 mismatch: $1"
}
extract() {
    unzip -p "$zip" "$1" > "$2" || fail "Cannot extract $1"
}
partition boot_a 12 67108864
partition system_a 14 4294967296
partition vendor_a 16 838860800
data=/dev/block/mmcblk0p67
[ "$(readlink -f /dev/block/bootdevice/by-name/userdata)" = "$data" ] &&
    grep -qx PARTNAME=userdata /sys/class/block/mmcblk0p67/uevent ||
    fail "Unexpected userdata partition"
. "$work/hashes"
echo 'progress 1.0 0' > "$out"
ui "Checking Android hardware support images..."
system=/dev/block/mmcblk0p14
vendor=/dev/block/mmcblk0p16
boot=/dev/block/mmcblk0p12
need_system=yes
need_vendor=yes
if [ "$(digest "$system")" = "$SYSTEM" ]; then need_system=no; fi
if [ "$(digest "$vendor")" = "$VENDOR" ]; then need_vendor=no; fi
progress 0.15
mnt=$work/data
mkdir "$mnt"
own_mount=yes
if "$bb" awk -v id="$(cat /sys/class/block/mmcblk0p67/dev)" \
    '$5=="/data" {if ($3==id && $4=="/" && / - ext4 / && $6 ~ /^rw,/) ok=1; else bad=1}
     END {exit (bad ? 2 : !ok)}' /proc/self/mountinfo; then
    own_mount=no
    mnt=/data
else
    [ "$?" = 1 ] || fail "Expected writable, unencrypted ext4 userdata on /data"
    mount -t ext4 -o rw,noatime "$data" "$mnt" || fail "Cannot mount ext4 userdata"
fi
stage=
cleanup() {
    cd /
    if [ -n "$stage" ]; then "$bb" rm -rf "$stage"; fi
    sync
    if [ "$own_mount" = yes ]; then umount "$mnt"; fi
}
trap cleanup EXIT
base=$mnt/.stowaways
dest=$base/sailfishos
[ ! -L "$base" ] || fail "Unsafe .stowaways path"
mkdir -p "$base"
[ ! -L "$dest" ] || fail "Unsafe root path"
write_image() {
    ui "Writing and verifying $2..."
    "$bb" dd if="$1" of="$2" bs=1048576 || fail "Write failed: $2"
    sync
    check "$2" "$3"
}
free=$("$bb" df -Pk "$mnt" | "$bb" awk 'END {print $4}')
if [ "${MODE:-install}" != install ]; then
    [ "$need_system$need_vendor" = nono ] || fail "Android base mismatch. No changes made."
    [ "$free" -ge 524288 ] || fail "512 MiB free required"
    [ -d "$dest" ] && grep -qx VERSION_ID=5.2.0.23 "$dest/etc/os-release" || fail "Expected Sailfish 5.2.0.23"
    [ "$(stat -c %u "$dest")" = 0 ] || fail "Unexpected root owner"
    stage=$("$bb" mktemp -d "$base/.update.XXXXXX")
    cd "$stage"
    extract upgrade.sh upgrade.sh
    . ./upgrade.sh
    exit 0
fi
if [ -e "$dest" ]; then
    [ -f "$dest/.amber-install-pending" ] || fail "Already installed. Use the update ZIP."
    [ "$need_system$need_vendor" = nono ] || fail "Incomplete Android base"
    check "$dest/boot/hybris-boot.img" "$BOOT"
    check "$dest/init-debug" "$INIT"
    write_image "$dest/boot/hybris-boot.img" "$boot" "$BOOT"
    rm "$dest/.amber-install-pending"
    ui "Installation completed. Reboot System."
    exit 0
fi
[ ! -e "$mnt/system/users" ] && [ ! -e "$mnt/misc/vold" ] || fail "Android userdata present. Back up, then Format Data for clean install."
[ "$free" -ge 9437184 ] || fail "At least 9 GiB free required"
stage=$("$bb" mktemp -d "$base/.install.XXXXXX")
cd "$stage"
ui "Extracting Sailfish OS..."
extract rootfs.tar.bz2 rootfs.tar.bz2
check rootfs.tar.bz2 "$ROOTFS"
mkdir root
"$bb" tar xjpf rootfs.tar.bz2 --numeric-owner -C root || fail "Root filesystem extraction failed"
rm rootfs.tar.bz2
test -x root/usr/lib/systemd/systemd
test -x root/sbin/preinit
test -u root/usr/bin/su
test ! -L root/etc/systemd/system/usb-moded.service
extract boot.img root/boot/hybris-boot.img
check root/boot/hybris-boot.img "$BOOT"
test "$(stat -c %s root/boot/hybris-boot.img)" = 67108864
extract init-release root/init-debug
check root/init-debug "$INIT"
chmod 755 root/init-debug
touch root/init_disable_telnet
progress 0.45
prepare() {
    ui "Unpacking $1..."
    extract "$1.img.gz" "$1.img.gz"
    "$bb" gunzip "$1.img.gz" || fail "Decompression failed: $1"
    check "$1.img" "$2"
}
if [ "$need_system" = yes ]; then prepare system "$SYSTEM"; fi
if [ "$need_vendor" = yes ]; then prepare vendor "$VENDOR"; fi
progress 0.65
if [ "$need_system" = yes ]; then write_image system.img "$system" "$SYSTEM"; fi
progress 0.80
if [ "$need_vendor" = yes ]; then write_image vendor.img "$vendor" "$VENDOR"; fi
progress 0.92
touch root/.amber-install-pending
mv root "$dest"
sync
write_image "$dest/boot/hybris-boot.img" "$boot" "$BOOT"
rm "$dest/.amber-install-pending"
trap - EXIT
cleanup
progress 1.0
ui "Sailfish OS installed on slot A. Reboot system now."

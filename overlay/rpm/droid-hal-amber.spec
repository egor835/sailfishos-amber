%define device Amber
%define rpm_device amber
%define vendor yandex
%define vendor_pretty Yandex
%define device_pretty Phone
%define droid_target_aarch64 1
%define installable_zip 1
# Amber 4.4 exposes binder, hwbinder and vndbinder directly via devtmpfs.
# Android init creates /linkerconfig/bootstrap itself before the bind mount.
%define makefstab_skip_entries /dev/binderfs /linkerconfig
%define straggler_files \
/bugreports\
/cache\
/d\
/product\
/sdcard\
/system_ext\
/verity_key

# Android mounts vendor from the DTB, so makefstab cannot see it.
%define custom_build_cmds install -m644 rpm/vendor.mount tmp/units/vendor.mount

%include rpm/dhd/droid-hal-device.inc

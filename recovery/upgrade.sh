# Sourced from install.sh in the temporary staging directory on userdata.
backup=$base/.amber06-before-07
modules=lib/modules/4.4.205-lineageos+
image=boot/hybris-boot.img
sensor=usr/lib/systemd/system/sensorfwd.service.d/50-amber.conf
load=etc/modules-load.d/amber-checksum.conf
wd=var/lib/waydroid
rc=$wd/overlay/system/etc/init/hw/init.rc
cfg=$wd/lxc/waydroid/config
nodes=$wd/lxc/waydroid/config_nodes
standard="$modules $image $sensor $load"
paths=$standard
previous=8fe5c64389673946f5be3039c3a6f36dfefb0254ad55ba8ffd18995f17c9f2c0
safe() {
    p=$dest
    for component in $(echo "$1" | "$bb" tr / ' '); do
        p=$p/$component
        [ ! -L "$p" ] || fail "Unexpected symlink: $1"
    done
}
for f in $paths "$rc" "$cfg" "$nodes"; do safe "$f"; done
[ ! -L "$backup" ] || fail "Unsafe backup path"
restore() {
    (cd "$backup" && "$bb" sha256sum -c checksums >/dev/null) || fail "Damaged backup"
    check "$backup/$image" "$previous"
    paths=$standard
    if [ -f "$backup/migrate" ]; then paths="$standard $rc $cfg $nodes"; fi
    for f in $paths; do
        [ -e "$backup/$f" ] || grep -Fxq "$f" "$backup/absent" || fail "Incomplete backup: $f"
        if [ -e "$backup/$f" ]; then
            mkdir -p "$stage/old/$(dirname "$f")"
            "$bb" cp -a "$backup/$f" "$stage/old/$f"
        fi
    done
    for f in $paths; do
        "$bb" rm -rf "$dest/$f"
        if [ -e "$stage/old/$f" ]; then
            mkdir -p "$dest/$(dirname "$f")"
            mv "$stage/old/$f" "$dest/$f"
        fi
    done
    sync
    write_image "$dest/$image" "$boot" "$previous"
    mv "$backup" "$stage/restored"
}
if [ "$MODE" = rollback ]; then
    [ -f "$backup/ready" ] || fail "No completed Amber06 backup"
    current=
    if [ -e "$dest/$image" ]; then current=$(digest "$dest/$image"); fi
    [ "$current" = "$BOOT" ] || [ "$current" = "$previous" ] || [ ! -e "$dest/$image" ] ||
        fail "Unrecognized installation"
    ui "Restoring Amber06 kernel and configuration..."
    restore
    progress 1.0
    ui "Amber06 restored. Reboot System."
    exit 0
fi
[ "$MODE" = update ] || fail "Unknown operation"
[ ! -e "$backup" ] || fail "Backup exists. Use rollback before retrying."
check "$dest/$image" "$previous"
check "$dest/init-debug" "$INIT"
[ -d "$dest/$modules" ] || fail "Missing kernel modules"
extract boot.img newboot
check newboot "$BOOT"
extract adaptation.tar adaptation.tar
check adaptation.tar "$ADAPTATION"
mkdir new
"$bb" tar xpf adaptation.tar --numeric-owner -C new
mkdir -p new/boot
mv newboot "new/$image"
if [ -e "$dest/$load" ]; then
    check "$dest/$load" 13fbc7ced07019c590e046d51641ede9ecbc89fc7cf8a1b81d694bb340bd75e4
fi
if [ -f "$dest/$rc" ] && [ "$(digest "$dest/$rc")" = 65fddbf49fe936336a0d924a9124eb00308438ee2ccccb119e0441f57b159ae1 ]; then
    # Remove only the known shared-PTY workaround. Keep hosthals and guest data.
    grep -qx 'lxc.pty.max = 0' "$dest/$cfg" || fail "Unexpected LXC config"
    grep -Fq 'defaults,gid=5,mode=600,create=dir' "$dest/$nodes" || fail "Unexpected LXC nodes"
    paths="$paths $rc $cfg $nodes"
    mkdir -p "new/$wd/lxc/waydroid"
    "$bb" sed 's/^lxc.pty.max = 0$/lxc.pty.max = 10/' "$dest/$cfg" > "new/$cfg"
    "$bb" sed 's/defaults,gid=5,mode=600,create=dir/defaults,mode=644,ptmxmode=666,create=dir/' "$dest/$nodes" > "new/$nodes"
    chmod 600 "new/$cfg" "new/$nodes"
    touch migrate
fi
progress 0.50
mkdir -m 700 save
touch save/absent
for f in $paths; do
    if [ -e "$dest/$f" ]; then
        mkdir -p "save/$(dirname "$f")"
        "$bb" cp -a "$dest/$f" "save/$f"
    else
        echo "$f" >> save/absent
    fi
done
check "save/$image" "$previous"
if [ -f migrate ]; then touch save/migrate; fi
touch save/ready
(cd save && "$bb" find . -type f -exec "$bb" sha256sum '{}' ';') > checksums
mv checksums save/
sync
mv save "$backup"
sync
undo() {
    trap - EXIT
    ui "Update failed. Restoring Amber06..."
    restore
    cleanup
    exit 1
}
trap undo EXIT
for f in $paths; do
    "$bb" rm -rf "$dest/$f"
    if [ -e "new/$f" ]; then
        mkdir -p "$dest/$(dirname "$f")"
        mv "new/$f" "$dest/$f"
    fi
done
check "$dest/$image" "$BOOT"
sync
progress 0.85
write_image "$dest/$image" "$boot" "$BOOT"
trap cleanup EXIT
progress 1.0
ui "Amber07 installed. Amber06 backup saved. Reboot System."

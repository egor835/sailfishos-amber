#!/bin/sh
set -eu
cd "$(dirname "$0")"
if [ "$(id -u)" = 0 ]; then
    echo "Install as defaultuser, not root" >&2
    exit 1
fi
bin=$HOME/.local/bin
units=$HOME/.config/systemd/user
drop=$units/waydroid-session.service.d/amber-cards.conf
share=$HOME/.local/share
apps=$share/applications
handler=$apps/waydroid.app.install.desktop
mkdir -p "$bin" "$units" "$apps"
if [ -e "$handler" ] && ! grep -qx 'X-Amber-Installer=true' "$handler"; then
    echo "Check existing $handler" >&2
    exit 1
fi
if [ "${1:-}" != remove ]; then
    test "$(uname -m)" = aarch64
    test -x /usr/bin/waydroid
    for f in amber-cards amber-apps amber-apps.service amber-cards.conf Install.qml; do
        test -s "$f"
    done
fi
systemctl --user stop waydroid-session.service
if [ -e "$units/amber-apps.service" ]; then
    systemctl --user stop amber-apps.service
    rm -f "$units/default.target.wants/amber-apps.service"
fi
if [ -x "$bin/amber-apps" ]; then "$bin/amber-apps" remove; fi
if [ "${1:-}" = remove ]; then
    rm -f "$handler" "$drop" "$share/amber-cards/Install.qml"
    update-desktop-database "$apps"
    rm -f "$bin/amber-cards" "$bin/amber-apk" "$bin/amber-apps" "$units/amber-apps.service"
    systemctl --user daemon-reload
    exit
fi
for f in amber-cards amber-apps; do
    cp "$f" "$bin/$f.new"
    chmod 755 "$bin/$f.new"
    mv "$bin/$f.new" "$bin/$f"
done
# Lipstick identifies running applications by executable. A symlink or
# another invocation of amber-cards would activate an Android card instead.
cp "$bin/amber-cards" "$bin/amber-apk.new"
mv "$bin/amber-apk.new" "$bin/amber-apk"
cp amber-apps.service "$units/"
mkdir -p "$(dirname "$drop")" "$share/amber-cards"
cp amber-cards.conf "$drop"
cp Install.qml "$share/amber-cards/"
cat > "$handler" <<EOF
[Desktop Entry]
Type=Application
Name=Install in Waydroid
Name[ru]=Установить в Waydroid
NoDisplay=true
X-Amber-Installer=true
X-Nemo-Application-Type=no-invoker
X-Nemo-Single-Instance=no
MimeType=application/vnd.android.package-archive;
Exec=$bin/amber-apk --install %u
Icon=waydroid

[X-Sailjail]
Sandboxing=Disabled
EOF
update-desktop-database "$apps"
systemctl --user daemon-reload

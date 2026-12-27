#!/bin/sh
set -eu
cd "$(dirname "$0")"
if [ "$(id -u)" = 0 ]; then
    echo "Install as defaultuser, not root" >&2
    exit 1
fi
bin=$HOME/.local/bin
units=$HOME/.config/systemd/user
mkdir -p "$bin" "$units"
if [ "${1:-}" = remove ]; then
    systemctl --user disable --now amber-apps.service
    "$bin/amber-apps" remove
    rm -f "$bin/amber-cards" "$bin/amber-apps" "$units/amber-apps.service"
    systemctl --user daemon-reload
    exit
fi
test "$(uname -m)" = aarch64
test -x /usr/bin/waydroid
test -s amber-cards
for f in amber-cards amber-apps; do
    cp "$f" "$bin/$f.new"
    chmod 755 "$bin/$f.new"
    mv "$bin/$f.new" "$bin/$f"
done
cp amber-apps.service "$units/"
systemctl --user daemon-reload
systemctl --user enable amber-apps.service
systemctl --user restart amber-apps.service

#!/bin/sh
set -eu

# Amber publishes the factory address in display order, unlike bdroid.bdaddr.
addr=$(/usr/bin/getprop persist.bt.address)
echo "$addr" | grep -Eq '^([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}$' || exit 1
case "$addr" in 00:00:00:00:00:00|FF:FF:FF:FF:FF:FF|ff:ff:ff:ff:ff:ff) exit 1;; esac
mkdir -p /var/lib/bluetooth
printf '%s\n' "$addr" > /var/lib/bluetooth/board-address
chmod 0644 /var/lib/bluetooth/board-address

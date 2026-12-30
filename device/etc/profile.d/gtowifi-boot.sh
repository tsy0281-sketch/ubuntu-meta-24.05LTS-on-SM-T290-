#!/bin/sh
# Sourced from /etc/bash.bashrc: run the USB network hook once per boot.
BID=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
[ -n "$BID" ] || exit 0
F=/var/run/.gtowifi-net.bid
[ -d /var/run ] || mkdir -p /var/run
[ "$(cat "$F" 2>/dev/null)" = "$BID" ] && exit 0
echo "$BID" > "$F"
[ -x /etc/profile.d/gtowifi-net.sh ] || exit 0
( setsid /etc/profile.d/gtowifi-net.sh >/dev/null 2>&1 & )

#!/bin/sh
# install.sh - install the gtowifi userspace files into a rootfs (run as root on the tablet).
# Usage:  sh install.sh [ROOT]     ROOT defaults to /  (e.g. /newroot when called from initramfs)
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
R=${1:-}

install -d "$R/usr/local/bin" "$R/etc/profile.d" "$R/etc/apt.conf.d"
for f in "$HERE"/usr-local-bin/*; do
    install -m 0755 "$f" "$R/usr/local/bin/$(basename "$f")"
done
install -m 0755 "$HERE/etc/profile.d/gtowifi-net.sh"  "$R/etc/profile.d/gtowifi-net.sh"
install -m 0755 "$HERE/etc/profile.d/gtowifi-boot.sh" "$R/etc/profile.d/gtowifi-boot.sh"
install -m 0644 "$HERE/etc/profile.d/proxy.sh"        "$R/etc/profile.d/proxy.sh"
install -m 0644 "$HERE/etc/apt.conf.d/99proxy"        "$R/etc/apt.conf.d/99proxy"

if [ -f "$R/etc/bash.bashrc" ] && ! grep -q gtowifi-boot "$R/etc/bash.bashrc"; then
    printf '\n. /etc/profile.d/gtowifi-boot.sh\n. /etc/profile.d/proxy.sh\n' >> "$R/etc/bash.bashrc"
fi

# Firefox proxy auto-config (only if Firefox lives in /opt/firefox)
if [ -d "$R/opt/firefox" ]; then
    install -d "$R/opt/firefox/defaults/pref"
    install -m 0644 "$HERE/firefox/defaults/pref/autoconfig.js" "$R/opt/firefox/defaults/pref/autoconfig.js"
    install -m 0644 "$HERE/firefox/gtowifi.cfg"                 "$R/opt/firefox/gtowifi.cfg"
fi

echo "installed into ${R:-/}"

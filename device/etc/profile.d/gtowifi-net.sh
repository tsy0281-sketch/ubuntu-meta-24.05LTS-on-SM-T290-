#!/bin/sh
# gtowifi USB network hook: adds a second ACM port (ttyGS1) and starts the serial proxy tunnel.
# Safe to run repeatedly; only does work when something is missing.

mount -t configfs none /sys/kernel/config 2>/dev/null
G=/sys/kernel/config/usb_gadget/g1

if [ -d "$G/functions/acm.gs0" ] && [ ! -d "$G/functions/acm.GS1" ]; then
    mkdir -p "$G/functions/acm.GS1" 2>/dev/null
    ln -s "$G/functions/acm.GS1" "$G/configs/c.1/" 2>/dev/null
    if [ -f "$G/UDC" ]; then
        echo "" > "$G/UDC"
        sleep 1
        echo msm_hsusb > "$G/UDC"
        sleep 2
    fi
fi

[ -c /dev/ttyGS1 ] || exit 0
[ -f /usr/local/bin/gtowifi-tunnel.py ] || exit 0

if ! pgrep -f gtowifi-tunnel.py >/dev/null 2>&1; then
    nohup setsid python3 /usr/local/bin/gtowifi-tunnel.py dev >/tmp/tunnel-dev.log 2>&1 &
fi

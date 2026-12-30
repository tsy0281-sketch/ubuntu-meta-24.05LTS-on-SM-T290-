#!/bin/sh
# gtowifi-wifi.sh - bring up WCNSS Wi-Fi (prima) on SM-T290
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
LOG=/var/log/gtowifi-wifi.log
log() { printf '%s %s\n' "$(cut -d' ' -f1 /proc/uptime 2>/dev/null)" "$*" >> "$LOG" 2>/dev/null; }
: > "$LOG" 2>/dev/null
log "wifi bringup start"

# 1) tell prima wlan driver where WCNSS_qcom_cfg.ini etc. live
if [ -e /sys/module/wlan/parameters/fwpath ]; then
  echo /lib/firmware/wlan/prima/ > /sys/module/wlan/parameters/fwpath 2>/dev/null
  log "fwpath=$(cat /sys/module/wlan/parameters/fwpath 2>/dev/null)"
fi

# 2) unblock rfkill (if any)
rfkill unblock all 2>/dev/null

# 3) power up WCNSS (write returns EFAULT on this kernel, but triggers the boot)
log "trigger /dev/wcnss_wlan"
printf '1' > /dev/wcnss_wlan 2>/dev/null
log "write done rc=$?"

# 4) wait for wlan0
i=0
while [ $i -lt 40 ]; do
  if [ -d /sys/class/net/wlan0 ]; then
    log "wlan0 appeared after ${i}s"
    break
  fi
  sleep 1
  i=$((i+1))
done
log "net: $(ls /sys/class/net 2>/dev/null | tr '\n' ' ')"
if [ -d /sys/class/net/wlan0 ]; then
  ip link set wlan0 up 2>/dev/null
  log "wlan0 flags: $(cat /sys/class/net/wlan0/flags 2>/dev/null) addr: $(cat /sys/class/net/wlan0/address 2>/dev/null)"
fi
dmesg 2>/dev/null | grep -iE "wcnss|pronto|subsys-pil|iris|wlan" | tail -40 >> "$LOG" 2>/dev/null
log "wifi bringup done"
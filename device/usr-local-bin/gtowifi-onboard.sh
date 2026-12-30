#!/bin/sh
# gtowifi-onboard.sh - keep Onboard (on-screen keyboard) alive
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export DISPLAY=:0
export HOME=/root
export XDG_RUNTIME_DIR=/run/user/0
export XDG_CURRENT_DESKTOP=MATE
LOG=/var/log/gtowifi-onboard.log
while true; do
  # wait until the MATE panel is up: it sets the workarea strut, so Onboard
  # docks below the panel instead of on top of it
  while ! pgrep -x mate-panel >/dev/null 2>&1; do sleep 1; done
  sleep 2
  onboard --startup-delay=1 >> "$LOG" 2>&1
  echo "$(cut -d' ' -f1 /proc/uptime 2>/dev/null) onboard exited rc=$?" >> "$LOG" 2>/dev/null
  sleep 2
done
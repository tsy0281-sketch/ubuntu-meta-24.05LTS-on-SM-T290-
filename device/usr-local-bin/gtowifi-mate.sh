#!/bin/sh
# gtowifi-mate.sh - start X11 + Ubuntu MATE (root, initramfs chroot, no systemd PID1)
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export DISPLAY=:0
export HOME=/root
export USER=root
export LOGNAME=root
export XDG_CONFIG_HOME=/root/.config
export XDG_DATA_HOME=/root/.local/share
export XDG_CACHE_HOME=/root/.cache
export XDG_RUNTIME_DIR=/run/user/0
export XDG_CURRENT_DESKTOP=MATE
export XDG_SESSION_DESKTOP=mate
export XDG_SESSION_TYPE=x11
export DESKTOP_SESSION=mate
export LP_NUM_THREADS=4
export GTK_OVERLAY_SCROLLING=0
FB=/sys/class/graphics/fb0
LOG=/var/log/gtowifi-mate.log

xlog() { printf '%s %s\n' "$(cut -d' ' -f1 /proc/uptime)" "$*" >> "$LOG" 2>/dev/null; }
: > "$LOG" 2>/dev/null
xlog "=== mate session start ==="

# 0) clean up leftovers (old GNOME/XFCE/MATE sessions, Xorg)
pkill -f 'fbde[s]k' 2>/dev/null
pkill -f 'gtowifi-lo[c]k' 2>/dev/null
pkill -f 'gtowifi-lockscree[n]' 2>/dev/null
pkill -f 'gnome-sessio[n]' 2>/dev/null
pkill -f 'gnome-shel[l]' 2>/dev/null
pkill -f 'xfce4-sessio[n]' 2>/dev/null
pkill -f 'xfwm[4]' 2>/dev/null
pkill -f 'xfdeskto[p]' 2>/dev/null
pkill -f 'xfce4-pane[l]' 2>/dev/null
pkill -f 'xfce4-power-mana[g]er' 2>/dev/null
pkill -f 'mate-sessio[n]' 2>/dev/null
pkill -f 'marc[o]' 2>/dev/null
pkill -f 'mate-pane[l]' 2>/dev/null
pkill -f 'tracker-miner' 2>/dev/null
pkill -f 'Xor[g] :0' 2>/dev/null
sleep 1

# 0b) zram swap (2 GB RAM, no swap partition)
if [ ! -e /sys/block/zram0/disksize ]; then modprobe zram >/dev/null 2>&1; fi
if [ -e /sys/block/zram0/disksize ] && ! grep -q zram0 /proc/swaps 2>/dev/null; then
  echo 1 > /sys/block/zram0/reset 2>/dev/null
  echo 1073741824 > /sys/block/zram0/disksize 2>/dev/null
  mkswap /dev/zram0 >/dev/null 2>&1
  swapon /dev/zram0 >/dev/null 2>&1 && xlog "zram swap enabled"
fi

# 1) system bus + fake logind
mkdir -p /run/dbus /var/lib/dbus "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"
if [ ! -s /var/lib/dbus/machine-id ]; then
  cat /etc/machine-id > /var/lib/dbus/machine-id 2>/dev/null || echo unknown > /var/lib/dbus/machine-id
fi
if ! pgrep -f 'dbus-daemon --syste[m]' >/dev/null 2>&1; then
  rm -f /run/dbus/pid /run/dbus/system_bus_socket
  dbus-daemon --system --fork --print-pid > /tmp/dbus-system.pid 2>/tmp/dbus-system.log
  xlog "started system dbus: $(cat /tmp/dbus-system.pid 2>/dev/null)"
fi
if ! pgrep -f 'gtw-logindi[.]py|gtw-login[d]' >/dev/null 2>&1; then
  setsid nohup python3 /usr/local/bin/gtw-logind.py >> /tmp/logind.log 2>&1 </dev/null &
  xlog "started login1 provider"
fi

# 1c) Wi-Fi bringup (WCNSS + prima) in the background
if [ -f /usr/local/bin/gtowifi-wifi.sh ]; then
  setsid sh /usr/local/bin/gtowifi-wifi.sh >>"$LOG" 2>&1 </dev/null &
  xlog "wifi bringup started"
fi
# NetworkManager for Wi-Fi (needs the system dbus above)
if [ -x /usr/sbin/NetworkManager ] && ! pgrep -x NetworkManager >/dev/null 2>&1; then
  setsid /usr/sbin/NetworkManager --no-daemon >>/tmp/nm.log 2>&1 </dev/null &
  xlog "NetworkManager started"
fi

# 2) udev for input devices
if [ -x /lib/systemd/systemd-udevd ] && ! pgrep -x systemd-udevd >/dev/null 2>&1; then
  SYSTEMD_IGNORE_CHROOT=1 setsid /lib/systemd/systemd-udevd --daemon >>"$LOG" 2>&1
  sleep 1
  udevadm trigger --subsystem-match=input --action=add >/dev/null 2>&1
  udevadm settle --timeout=5 >/dev/null 2>&1
  xlog "udev triggered (input only)"
fi

# 3) Xorg on fbdev
setsid Xorg :0 -br -nolisten tcp -logfile /tmp/X.log >>"$LOG" 2>&1 &
i=0
while [ $i -lt 60 ]; do
  [ -S /tmp/.X11-unix/X0 ] && break
  sleep 0.5
  i=$((i+1))
done
xlog "X up after $i ticks"
XPID=$(pgrep -f 'Xor[g] :0' | head -1)
[ -n "$XPID" ] && echo "$XPID" > /tmp/xorg.pid
[ -e "$FB/blank" ] && echo 0 > "$FB/blank"
# never let X's own blanking / DPMS switch the panel off: this fbdev panel
# does not come back from DPMS-off (black screen), and we run our own lock screen
xset s off -dpms >>"$LOG" 2>&1
xlog "xset s off -dpms: $(xset q 2>/dev/null | grep -m1 'DPMS is')"

# 4) session bus
if [ -z "$DBUS_SESSION_BUS_ADDRESS" ]; then
  eval "$(dbus-launch --sh-syntax 2>>"$LOG")"
  xlog "session bus: $DBUS_SESSION_BUS_ADDRESS"
fi

# 4b) MATE: no compositor (marco plain CPU blit is much faster on llvmpipe-less fbdev)
gsettings set org.mate.Marco.general compositing-manager false >>"$LOG" 2>&1
gsettings set org.mate.Marco.general compositing-fast-alt-tab false >>"$LOG" 2>&1
# kernel 4.9 breaks GLib's waitid child watch -> mate-session thinks any required
# component died at once and respawns it in an endless loop (caja). So do NOT let
# mate-session own caja: we start caja ourselves below.
gsettings set org.mate.session.required-components filemanager '' >>"$LOG" 2>&1
gsettings set org.mate.session.required-components dock '' >>"$LOG" 2>&1

# mate-screensaver's own blank/lock screens render black on this GL-less fbdev
# setup, so keep it idle-disabled; gtowifi-lockd + gtowifi-lockscreen below do locking
gsettings set org.mate.screensaver idle-activation-enabled false >>"$LOG" 2>&1
gsettings set org.mate.screensaver power-management-delay 0 >>"$LOG" 2>&1

# 5) MATE session
setsid mate-session >>"$LOG" 2>&1 &
GPID=$!
sleep 12
if pgrep -x mate-session >/dev/null 2>&1; then
  xlog "mate-session is running"
else
  xlog "mate-session NOT running after 12s"
fi
# file manager + desktop icons (own process, not a mate-session child)
# --force-desktop: draw desktop icons even if preference says otherwise;
# --no-default-window: don't pop a file browser window on login
if ! pgrep -x caja >/dev/null 2>&1; then
  setsid caja --force-desktop --no-default-window >>"$LOG" 2>&1 &
  xlog "caja started"
fi
xlog "=== mate session ready (pid $(pgrep -x mate-session | head -1)) ==="
# orientation: when Xorg runs rotated, X starts in 800x1280; switch to the
# rotated 1280x800 mode only now that X + input devices are fully up
# (switching 2s after Xorg start makes fbdev driver segfault)
ROT=$(cat /root/.gtowifi-rotation 2>/dev/null)
case "$ROT" in
  CW|CCW)
    xrandr --output default --mode 1280x800 >>"$LOG" 2>&1
    sleep 1
    xlog "rotation $ROT -> mode 1280x800 ($(xdpyinfo 2>/dev/null | grep dimensions))"
    # full-screen: the mdss fb base pipe was built at X start from var 1280x800
    # (800x800 = half screen). Rebuild it for the rotated 1280x800 layout.
    if [ -x /usr/local/bin/gtowifi-screenfix.sh ]; then
      sh /usr/local/bin/gtowifi-screenfix.sh
    fi
    ;;
esac
# touchscreen follows the screen rotation (fbdev Rotate only turns the picture)
if [ -f /usr/local/bin/gtowifi-touch.sh ]; then
  sh /usr/local/bin/gtowifi-touch.sh >>"$LOG" 2>&1
fi
# on-screen keyboard supervisor (Onboard tends to die silently; keep it alive)
if [ -f /usr/local/bin/gtowifi-onboard.sh ]; then
  if ! pgrep -f 'gtowifi-onboar[d]' >/dev/null 2>&1; then
    setsid sh /usr/local/bin/gtowifi-onboard.sh >>"$LOG" 2>&1 </dev/null &
    xlog "onboard supervisor started"
  fi
fi
# idle lock screen: full-screen PIN pad, unlock PIN = root password (1234)
# locks after 5 min without touch/key input (GTOWIFI_LOCK_TIMEOUT overrides)
if [ -x /usr/local/bin/gtowifi-lockd ]; then
  if ! pgrep -f 'gtowifi-lock[d]' >/dev/null 2>&1; then
    setsid /usr/local/bin/gtowifi-lockd >>"$LOG" 2>&1 </dev/null &
    xlog "lock daemon started"
  fi
fi
wait $GPID
xlog "mate-session exited; stopping X"
pkill -f 'Xor[g] :0' 2>/dev/null
exit 0
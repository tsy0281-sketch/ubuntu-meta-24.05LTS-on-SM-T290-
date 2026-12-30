#!/bin/sh
# gtowifi-rotate.sh - cycle screen rotation: normal -> CW -> UD -> CCW -> normal
# Edits /etc/X11/xorg.conf (Xorg fbdev driver "Rotate" option + Modes line),
# then restarts the X session (gtowifi-gnome-ui.sh supervisor brings it back up).
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
CONF=/etc/X11/xorg.conf
STATE=/root/.gtowifi-rotation
LOG=/var/log/gtowifi-rotate.log
[ -f "$CONF" ] || { echo "$(date '+%F %T') no $CONF" >> "$LOG"; exit 1; }
cur=$(cat "$STATE" 2>/dev/null)
case "$cur" in
  normal) next=CW ;;
  CW)     next=UD ;;
  UD)     next=CCW ;;
  CCW)    next=normal ;;
  *)      next=CW ;;
esac
sed -i '/Option "Rotate"/d' "$CONF"
if [ "$next" != "normal" ]; then
  sed -i "/Driver \"fbdev\"/a\\    Option \"Rotate\" \"$next\"" "$CONF"
fi
if [ "$next" = "CW" ] || [ "$next" = "CCW" ]; then
  sed -i 's/Modes "800x1280"/Modes "1280x800"/' "$CONF"
else
  sed -i 's/Modes "1280x800"/Modes "800x1280"/' "$CONF"
fi
echo "$next" > "$STATE"
echo "$(date '+%F %T') rotate -> $next (was ${cur:-none})" >> "$LOG"
# stop the session; gtowifi-mate.sh exits and the supervisor restarts X with new conf
pkill -x mate-session
sleep 1
if pgrep -x mate-session >/dev/null 2>&1; then
  pkill -9 -x mate-session
fi
exit 0
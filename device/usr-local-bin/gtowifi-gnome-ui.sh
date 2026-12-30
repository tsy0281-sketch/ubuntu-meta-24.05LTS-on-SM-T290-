#!/bin/sh
# gtowifi-gnome-ui.sh - session supervisor started by init-v7 (same path, now supervises MATE)
PIDF=/tmp/sup-gnome.pid
if [ -f "$PIDF" ]; then
  old=$(cat "$PIDF" 2>/dev/null)
  if [ -n "$old" ] && [ -d "/proc/$old" ]; then
    if tr '\0' ' ' < "/proc/$old/cmdline" 2>/dev/null | grep -q 'gtowifi-gnome-ui'; then
      exit 0
    fi
  fi
fi
echo $$ > "$PIDF"
while :; do
  sh /usr/local/bin/gtowifi-mate.sh
  sleep 3
done
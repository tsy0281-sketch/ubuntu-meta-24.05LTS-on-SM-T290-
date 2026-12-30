#!/bin/sh
# gtowifi-touch.sh - align the touchscreen with the current screen rotation
# (Xorg fbdev "Rotate" option only turns the picture; touch keeps its own axes)
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export DISPLAY=:0
ROT=$(cat /root/.gtowifi-rotation 2>/dev/null)
case "$ROT" in
  CW)  M="0 1 0 -1 0 1 0 0 1" ;;
  CCW) M="0 -1 1 1 0 0 0 0 1" ;;
  UD)  M="-1 0 1 0 -1 1 0 0 1" ;;
  *)   M="1 0 0 0 1 0 0 0 1" ;;
esac
ids=$(xinput list --short 2>/dev/null | grep -i fts_ts | grep -o 'id=[0-9]*' | cut -d= -f2)
[ -z "$ids" ] && ids=6
for id in $ids; do
  if xinput list-props "$id" 2>/dev/null | grep -q 'Coordinate Transformation Matrix'; then
    xinput set-prop "$id" 'Coordinate Transformation Matrix' $M 2>/dev/null \
      && echo "$(cut -d' ' -f1 /proc/uptime) touch rotation=$ROT matrix=[$M] on device id=$id"
  fi
done
exit 0
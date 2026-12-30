#!/bin/sh
# gtowifi-screenfix.sh - full-screen fix for the rotated 1280x800 MATE session.
#
# On this fbdev/mdss kernel the base fb pipe (SSPP) geometry is fixed when the
# pipe is created, from the fb_var at that moment:
#   src.width  = fix.line_length / 4      src.height = var.yres
#   dst.rect   = MIN(var.xres, 800) x var.yres
# Xorg + fbdev driver run with Option "Rotate" "CW" and a 1280x800 screen: they
# write 800x1280 rotated pixels into fb0 with a 5120-byte row pitch
# (1280 px per row).  If the pipe was built at X start from var 1280x800, it is
# only 800x800 -> the lower 480 rows of the panel stay black (half screen).
#
# Fix: set var 1280x1280 (line_length = 5120, yres = 1280), power the panel
# down/up so mdss frees and re-creates the fb pipe, then kick one pan_display.
# New pipe: src 1280x1280, dst 800x1280 -> full panel.
# Only needed for CW/CCW (1280x800 modeline); normal/UD (800x1280) are fine.
FB=/sys/class/graphics/fb0
LOG=/var/log/gtowifi-mate.log
PY=/usr/local/bin/gtowifi-fbvar.py

sf_log() { printf '%s screenfix: %s\n' "$(cut -d' ' -f1 /proc/uptime)" "$*" >> "$LOG" 2>/dev/null; }

[ -e "$FB/blank" ] || exit 0
sf_log "start: stride=$(cat $FB/stride 2>/dev/null) mode=$(cat $FB/mode 2>/dev/null)"

# 1) var xres=1280 (line_length 5120) and yres=1280
python3 "$PY" 1280 1280 1280 1280 0 0 >> "$LOG" 2>&1

# 2) power down (frees the fb base pipe), then up again.
#    NOTE: must write 4 (FB_BLANK_POWERDOWN).  Writing 1 (FB_BLANK_NORMAL) is a
#    no-op here: for a video-mode panel mdss_fb_blank_sub() just returns 0
#    while the panel is interactive-on, so the pipe never gets freed.
echo 4 > "$FB/blank"
sleep 1
echo 0 > "$FB/blank"
sleep 1

# 3) one pan -> mdss_mdp_overlay_pan_display() re-creates the pipe from the var
echo 0,0 > "$FB/pan"
sleep 0.5

sf_log "done: stride=$(cat $FB/stride 2>/dev/null) mode=$(cat $FB/mode 2>/dev/null)"
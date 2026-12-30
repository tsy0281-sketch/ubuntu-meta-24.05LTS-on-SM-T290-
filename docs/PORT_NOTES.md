# Port notes — what works, what does not, and the evidence

Device: Samsung SM-T290 (`gtowifi`), SDM429 / msm8917, 2 GB RAM, 800×1280 panel.
Kernel: downstream 4.9.227-perf built by postmarketOS. Rootfs: Ubuntu MATE on `mmcblk0p69`
(ext4), entered by chroot from a custom initramfs (`boot/init`). No systemd as PID 1.

---

## 1. Display: the "half screen" bug on rotated modes

Symptom: in CW or CCW rotation (1280×800) the panel only showed a square-ish 800×800
area — the top half in portrait-like layouts.

Cause: on this mdss/fbdev kernel the MDP base pipe (SSPP) geometry is fixed **when the pipe
is created**, from the current `fb_var_screeninfo`:

```
src.width  = fix.line_length / 4        (line_length from the var)
src.height = var.yres
dst.rect   = MIN(var.xres, 800) × var.yres
```

Xorg's fbdev driver with `Option "Rotate" "CW"` and a 1280×800 screen writes rotated pixels
with a 5120-byte pitch (1280 px per row). If the pipe was built when the var was still
800×1280 / 800×800, the pipe only covers 800×800 → the rest of the panel stays black.

Fix (`gtowifi-screenfix.sh` + `gtowifi-fbvar.py`):

1. `FBIOPUT_VSCREENINFO` with `xres=1280, yres=1280` (line_length becomes 5120),
2. `echo 4 > /sys/class/graphics/fb0/blank` — `FB_BLANK_POWERDOWN`, this is what frees the
   base pipe. **Writing `1` (FB_BLANK_NORMAL) is a no-op** here: for a video-mode panel
   `mdss_fb_blank_sub()` returns 0 while the panel is interactive-on,
3. `sleep 1`, then `echo 0 > blank` (unblank → pipe re-created from the new var),
4. `sleep 1`, then `echo 0,0 > /sys/class/graphics/fb0/pan` → triggers
   `mdss_mdp_overlay_pan_display()`.

Resulting pipe: `src 1280×1280`, `dst 800×1280` — full panel. Verified via
`/sys/class/graphics/fb0/{virtual_size,stride}` = `1280,1280` / `5120` and a full screenshot.

The pipe is only freed by `mdss_mdp_overlay_off()`, hence the power-down step. The fix runs
from `gtowifi-mate.sh` right after the mode switch to 1280×800 (only for CW/CCW; normal and
UD 800×1280 are fine as-is).

## 2. Rotation / touch / keyboard

- `gtowifi-rotate.sh` cycles normal → CW → UD → CCW by editing `/etc/X11/xorg.conf`
  (`Option "Rotate"` and the `Modes` line), stores the state in `/root/.gtowifi-rotation`
  and restarts the MATE session; the supervisor (`gtowifi-gnome-ui.sh`) brings X back.
- `gtowifi-touch.sh` applies the matching `Coordinate Transformation Matrix` to the
  ft5x06 (`fts_ts`) xinput device, because Xorg's fbdev Rotate only turns the picture.
- `gtowifi-onboard.sh` keeps Onboard alive (it docks below the MATE panel via workarea strut).
- `gtowifi-lockd` polls the X idle counter (libXss) and launches `gtowifi-lockscreen`
  (GTK, Ubuntu-style purple gradient, big clock, PIN pad; unlock checks against
  `/etc/shadow` root hash). Default timeout 300 s, `GTOWIFI_LOCK_TIMEOUT` overrides.

## 3. Wi-Fi: blocked by TrustZone

`wlan0` never appears. The boot chain dies in the Qualcomm Peripheral Loader:

```
scm_call failed: func id 0x42000201, ret: -2
wcnss: Initializing image failed(rc:-22)
Peripheral Loader failed on WCNSS.
```

`0x42000201` is SMC64|SIP, service 2 (PIL), command 1 = `PAS_INIT_IMAGE`; `-2` is
`SCM_EINVAL_ARG` (EINVAL). The image is rejected by the secure side, so the WCNSS DSP
never boots and the prima driver has nothing to attach to.

What was ruled out, with evidence:

- **Firmware**: `/lib/firmware/wcnss.*` (and `wlan/`) are byte-identical to the stock
  Samsung `/system/etc/firmware` files.
- **Device tree**: the WCNSS nodes in our boot image's two FDTs are identical to the
  stock `boot_stock_p58.img` — `qcom,pas-id = 6`, `wcnss_fw_region@0` reg
  `0x8ce00000,0x700000`, `qcom,is-pronto-v3`, `has-pronto-hw`, etc.
- **Kernel SCM arguments**: disassembled both the stock 4.9.337 kernel and ours around the
  single `movz/movk` pair that builds `0x02000201`; the arginfo (`0x82` =
  SCM_ARGS(2, SCM_VAL, SCM_RW)), register setup and `bl scm_call2` are identical.
- `qcom,pil-no-auth` in DT: makes `subsys-pil-tz` skip authentication *and* reset entirely,
  so WCNSS never starts — not a fix.
- USB Wi-Fi dongles: no `USB_OTG` and no RTL8XXXU/MT7601U/ATH9K_HTC/RT2800USB/BRCMFMAC
  drivers in this kernel.
- Prebuilt postmarketOS mainline images for `samsung-gtowifi`: do not exist (404).

Remaining hypotheses: the bootloader reports `androidboot.verifiedbootstate=orange`
(our boot image is unsigned / SignerVer02 patched), and TrustZone refuses PIL
authentication in that state. Closing that loop needs a TrustZone side check we could not
do from Linux. A mainline kernel with its own `qcom_wcnss` remoteproc (no TZ call) would be
the real fix, but there is no ready-made port for this device.

## 4. Audio: no driver stack, no firmware

- `/proc/asound/cards` → `--- no soundcards ---`; `/dev/snd` only contains `timer`.
- Kernel config has `CONFIG_SND=y` and `CONFIG_SND_SOC=y` (core only) —
  no machine driver, no QDSP6/apr/q6asm, no SLIMBUS codec driver, no WCD codec.
- `/lib/firmware` has only `wcnss.*` and `wlan`; the vendor partition (`mmcblk0p64`) has no
  `adsp.mdt` either. The audio DSP `subsys1` (adsp) state is `OFFLINING`.
- Vendor partition *does* contain the amp firmware `aw87319l_spk.bin` / `aw87319r_spk.bin`
  (AWINIC AW87319 speaker amps) and `adsprpcd`, so the hardware exists.
- `/sys/kernel/boot_adsp/boot` exists, so the ADSP can be triggered — but with no firmware
  and no kernel drivers it has nothing to run.

Making the speaker work requires (a) ADSP firmware blobs from the official Samsung ROM,
(b) a kernel with the Qualcomm ASoC/MSM 4.9 audio drivers enabled, and (c) TrustZone to
allow the ADSP to boot (same gate as WCNSS). Not attempted beyond the checks above.

## 5. Network over USB: the serial tunnel

Since Wi-Fi is unavailable, the tablet gets internet through the cable:

- The gadget (`configfs usb_gadget/g1`) already has `acm.gs0` for the console (`ttyGS0`).
  `gtowifi-net.sh` adds `acm.GS1` (`ttyGS1`), rebinds the UDC (`msm_hsusb`), and starts
  `/usr/local/bin/gtowifi-tunnel.py dev`. On Windows this is a second `USB Serial Device`
  (here COM17) with VID 0x18D1 / PID 0x4EE7.
- Frame protocol over the raw serial line (115200 8N1): 1-byte type + 2-byte big-endian
  length + payload. Types: `OPEN(cid, hostlen, host, port)`, `OK/ERR(cid)`,
  `DATA(cid, bytes)`, `CLOSE(cid)`, `TIME(epoch u32)`.
- Device side runs a SOCKS5 (CONNECT, IPv4/domain) + HTTP proxy (absolute-URI and CONNECT)
  on `127.0.0.1:1080`. PC side (`pc/tunnel.py`) opens real sockets with Python.
- Clock sync: the PC sends `TIME` on connect and every 5 minutes; the device runs
  `date -u -s @<epoch>` when off by more than 2 min (no RTC → TLS cert validation fails
  otherwise).
- `gtowifi-boot.sh` is sourced from `/etc/bash.bashrc` (the console is a non-login
  `bash -i`, so `/etc/profile.d` is never read on its own). It keys on
  `/proc/sys/kernel/random/boot_id` so it runs once per boot.
- Throughput ≈ 11 KB/s (115200 baud). Fine for apt small packages and text pages.

Alternatives tried and rejected on this kernel: RNDIS and CDC-NCM gadgets over
`msm_hsusb` — Windows enumerates them, but NCM has RX 0 frames / RX errors and RNDIS fails
to start (`CM_PROB_FAILED_START`).

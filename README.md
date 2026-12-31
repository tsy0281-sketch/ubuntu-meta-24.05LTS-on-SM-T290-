# samsung-gtowifi-ubuntu

Ubuntu MATE 24.x on the **Samsung Galaxy Tab A 8.0 (2019) — SM-T290 (`gtowifi`, Snapdragon 429 / msm8917)**, booted with a custom initramfs that chroots into an Ubuntu rootfs located on the internal eMMC (`mmcblk0p69`), running on the postmarketOS-built downstream 4.9 kernel.

This repository holds the userspace scripts, boot hooks and PC-side tools that make the port usable:

- full-screen fix for the rotated 1280×800 MATE session (the notorious "half screen"),
- rotation, touchscreen alignment and on-screen keyboard supervisor,
- a GTK lock screen with PIN pad and idle auto-lock,
- **network over the USB cable** (a SOCKS5/HTTP proxy tunnel over the second USB ACM port) for devices whose Wi-Fi is blocked,
- README + notes documenting what works, what does not, and why.

## Status

| Feature | State | Notes |
|---|---|---|
| Ubuntu MATE desktop (Xorg fbdev) | works | `gtowifi-mate.sh`, chroot from initramfs, no systemd as PID 1 |
| Full-screen rotated display (1280×800) | works | `gtowifi-screenfix.sh` — rebuilds the mdss fb pipe |
| Screen rotation (normal / CW / UD / CCW) | works | `gtowifi-rotate.sh` + `gtowifi-touch.sh` |
| Touchscreen | works | coordinate matrix follows rotation |
| On-screen keyboard (Onboard) | works | `gtowifi-onboard.sh` supervisor |
| Lock screen + PIN | works | `gtowifi-lockd` + `gtowifi-lockscreen`, unlock with root password |
| USB serial console (`ttyGS0`) | works | usable from any OS with a serial terminal at 115200 |
| **Internet via USB tunnel** | works | second ACM port `ttyGS1` ↔ PC, SOCKS5 + HTTP on `127.0.0.1:1080`, auto clock sync |
| Firefox with locked proxy | works | auto-config forces SOCKS5 127.0.0.1:1080 |
| Built-in Wi-Fi (`wlan0`) | **not working** | TrustZone refuses WCNSS firmware auth (`PAS_INIT_IMAGE` → `-EINVAL`) |
| Speaker / audio | **not working** | kernel has no Qualcomm ASoC machine/codec drivers and no ADSP firmware |

See [`docs/PORT_NOTES.md`](docs/PORT_NOTES.md) for the gory details behind Wi-Fi and audio.

## Hardware / software baseline

| | |
|---|---|
| Device | Samsung SM-T290, codename `gtowifi` (Galaxy Tab A 8.0 2019, Wi-Fi only) |
| SoC | Qualcomm Snapdragon 429 (SDM429 / msm8917), 4× Cortex-A53 |
| RAM / storage | 2 GB / 32 GB eMMC (70 partitions) |
| Display | 800×1280 portrait panel, 1280×800 used rotated |
| Kernel | downstream 4.9.227-perf (built by postmarketOS, Alpine gcc 14.2.0) |
| Boot image | `mmcblk0p58`, 64 MB Android boot image (page 2048, SignerVer02 + AVBf footer), custom initramfs |
| Rootfs | Ubuntu on `mmcblk0p69` (ext4), `/dev/mmcblk0p70` spare |
| Console | USB CDC-ACM gadget `ttyGS0` (115200 8N1) |

## Repository layout

```
boot/
  init                 custom initramfs /init (busybox): takes over fb0 (splash),
                       mounts rootfs p69, launches the session supervisor,
                       sets up usb gadget acm.gs0, then loops bash on ttyGS0
  buildboot.py         repacks a 64 MB boot image with a new /init
device/
  usr-local-bin/       scripts installed to /usr/local/bin on the tablet
  etc/profile.d/       gtowifi-net.sh (2nd ACM + tunnel), gtowifi-boot.sh (once-per-boot hook), proxy.sh
  etc/apt.conf.d/      99proxy
  firefox/             autoconfig.js + gtowifi.cfg (lockPref SOCKS5 127.0.0.1:1080)
pc/
  tunnel.py            PC side of the tunnel (same file as the device side)
  start-tunnel.ps1     auto-detects Python/COM port and runs the PC tunnel
  Start-Tunnel.cmd     double-click launcher for Windows
tools/
  mdtinfo.py           dump ELF program headers of a Qualcomm .mdt
  fdtinfo.py           scan/parse FDT blobs in a boot image
```

## Install (device side)

Assuming the rootfs already has Ubuntu MATE installed on `mmcblk0p69` and you are logged in as root on the serial console (`ttyGS0`, 115200):

```sh
# 1. scripts
cp device/usr-local-bin/* /usr/local/bin/
chmod 755 /usr/local/bin/gtowifi-* /usr/local/bin/gtw-logind.py

# 2. tunnel / proxy hooks
cp device/etc/profile.d/gtowifi-net.sh   /etc/profile.d/
cp device/etc/profile.d/gtowifi-boot.sh  /etc/profile.d/
cp device/etc/profile.d/proxy.sh         /etc/profile.d/
cp device/etc/apt.conf.d/99proxy         /etc/apt/apt.conf.d/
chmod 755 /etc/profile.d/gtowifi-net.sh /etc/profile.d/gtowifi-boot.sh

# hook the once-per-boot bootstrap into bash (the console is a non-login bash -i)
grep -q gtowifi-boot /etc/bash.bashrc || printf '\n. /etc/profile.d/gtowifi-boot.sh\n. /etc/profile.d/proxy.sh\n' >> /etc/bash.bashrc

# 3. Firefox proxy auto-config (install Firefox under /opt/firefox)
cp device/firefox/defaults/pref/autoconfig.js /opt/firefox/defaults/pref/autoconfig.js
cp device/firefox/gtowifi.cfg                 /opt/firefox/gtowifi.cfg
mkdir -p /opt/firefox/defaults/pref
```

The boot image (`boot/init` + `buildboot.py`) is only needed if you are rebuilding the initramfs yourself; see `buildboot.py` for the exact layout (page 2048, kernel from the source boot image kept as-is, new gzip cpio ramdisk with `init` replaced, 64 MB padded, `SignerVer02` + `AVFf` footer).

## Using the internet over USB tunnel

1. Plug the tablet into the PC with a data cable.
2. On the PC run `pc/Start-Tunnel.cmd` (or `.\start-tunnel.ps1`). It finds Python, installs `pyserial` into `pylibs/` if missing, picks the highest COM port (the tablet's second ACM port) and keeps the window open.
3. Keep that window open. On the tablet:
   - `curl`, `wget`, `git` and `apt` work in any shell (the proxy env + apt.conf are preconfigured);
   - Firefox is locked to SOCKS5 `127.0.0.1:1080` via autoconfig;
   - GUI apps that ignore env vars: set proxy manually to SOCKS5 127.0.0.1 1080.

How it works: a second USB ACM function `acm.GS1` is added to the gadget at boot (into `configfs` `usb_gadget/g1`); both sides exchange length-prefixed frames (`OPEN/OK/ERR/DATA/CLOSE/TIME`) over the raw serial line; the device runs a tiny SOCKS5 + HTTP proxy; the PC side opens the real sockets. The PC also pushes its clock every 5 min so TLS certificates stay valid on the RTC-less tablet.

Speed is bounded by the 115200 baud ACM line, roughly 11 KB/s. It is fine for apt (small packages), text pages and browsing, not for video.

## Known limitations

- **Wi-Fi does not work on this kernel** — not a configuration issue. See `docs/PORT_NOTES.md`.
- **Audio does not work** — the 4.9 kernel has no ASoC machine driver / codec and no ADSP firmware is present.
- The tablet has no RTC: the clock is set by the tunnel. Without the tunnel the date resets to 1970/2018 and HTTPS fails.
- The tunnel needs the PC side running; closing the window cuts the tablet's internet.

## License

MIT — see [LICENSE](LICENSE).

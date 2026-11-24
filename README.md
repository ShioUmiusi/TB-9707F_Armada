# Armada on the Lenovo Legion Y700 (2022, TB-9707F) — experimental

This is an **unofficial, experimental** port of [Armada](https://github.com/armada-os/armada)
to the **Lenovo Legion Y700 (2022), model TB-9707F** (Qualcomm Snapdragon 870, SM8250-AC).
It is not supported by the Armada project: report problems here, not upstream.

> [!WARNING]
> **This is bring-up, not an installable image yet.** There are no release images in this
> repo. The upstream half is the mainline kernel in [`../kernel/`](../kernel/README.md) and
> the Ubuntu userspace in [`../rootfs-ubuntu/`](../rootfs-ubuntu/README.md); this repo only
> collects what is needed to put a SteamOS-like session on top of them.
> Keep the stock-Android backup in `<your own stock backup>` — it is the only way back.

## Status

Hardware state comes from the mainline bring-up on this board (see `../docs/STATE.md` and
`../kernel/README.md`). "Works" means verified on the device under mainline Linux + Ubuntu;
it does **not** mean verified inside Armada yet.

| Feature | Status |
| --- | --- |
| Display, 1600×2560, 120 Hz, landscape | ✅ |
| Adaptive brightness (ALS) | ✅ |
| Touchscreen | ✅ |
| GPU (Adreno 650, Turnip/Freedreno) | ✅ |
| Hardware video decoding | ✅ |
| Speakers, headphone jack, microphone | ✅ |
| Vibration motors (2× AW8697) | ✅ |
| Wi-Fi, Bluetooth | ✅ |
| Sensors (accelerometer, gyroscope, light) | ✅ |
| Rear camera: OV13B10 + GT9768 VCM via libcamera (image quality not tuned) | ✅ |
| Front camera (S5K4H7) | ❌ no mainline driver yet |
| USB-C DisplayPort Alt Mode | ⚠️ untested |
| Charging above ~27 W (SMB1396 2:1 charge pump) | ❌ no mainline driver yet; see below |
| Steam / gamescope session on this board | ❌ not started |
| Hall sensor | ❌ |

### Charging and heat

The board charges at ~9 V / 1 A through the PM8150B alone (10–11 W usable). Full-speed
charging needs the **SMB1396** charge pump, which has no mainline driver: 3 A for 6 s already
hits the 45 °C charger wall. Until that driver exists, a session that draws 15 W while
plugged in will drain faster than it charges. Chain model and evidence:
`../docs/04-hardware/charge-pump-chain.md`.

The panel is an EDID-less internal panel, so gamescope needs Armada's EDID-synthesis patches
(`packages/gamescope/patches/0002`, `0003`) — without them there is no display mode list to
pick from.

## What this repo will contain

| Piece | Source | Note |
| --- | --- | --- |
| kernel `Image` + `y700-dtb` | [`../kernel/`](../kernel/README.md) | our patches, our DT; Armada's kernel patches target SM8550/8650/8750 and are taken case by case |
| gamescope patches | armada-os `packages/gamescope/patches/` (31 patches) | EDID synthesis, display profiles, HDR/gamma22, `drm-lease-v1` |
| gamescope session, FEX, InputPlumber, jupiter-hw-support | armada-os `packages/*` | pinned per import in `PATCHES.md` |
| desktop | KDE (armada-os `packages/kwin/`) | SteamOS desktop mode is KDE; the GNOME work in `../rootfs-ubuntu/` belongs to the Ubuntu variant only |
| flash script + rollback notes | this repo | — |

Not shipped here: the Steam client, Proton/FEX runtime binaries, Armada's
bootc/UEFI/OpenABL/dtbloader delivery mechanism. The last step — installing the session
layer and Steam — is the user's, so this repo stays a bring-up kit and not a redistribution.

## Installation

Not available yet. The order of work is: mainline base (kernel + userspace) → Ubuntu variant
releasable → this repo. When it exists, installation will follow the same shape as
[armada-tb321fu](https://github.com/enij90/armada-tb321fu): unlock bootloader → flash
`boot.img` → flash the session image → first boot.

## Going back to Android

The stock images are kept in `<your own stock backup>` (boot_a/boot_b, super, dtbo, vbmeta,
misc…). Restore: `fastboot --set-active=a`, flash those partitions, then `fastboot -w`.
`userdata` needs no backup.

## Rules that apply here

Nothing lands unverified; every imported component records its upstream pin (URL + commit) in
`PATCHES.md`; no host firmware; no Valve binaries.

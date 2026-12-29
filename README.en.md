# TB-9707F Armada

[中文](README.md) | [English](README.en.md)

Game session port for the Lenovo Legion Y700 (2022, TB-9707F, SM8250-AC).
Upstream: [armada-os](https://github.com/armada-os/armada) (SteamOS-like Linux for ARM handhelds).

> [!WARNING]
> Bring-up stage; **no flashable images here**. The platform half is [TB-9707F_Mainline](https://github.com/ShioUmiusi/TB-9707F_Mainline) plus [TB-9707F_Ubuntu](https://github.com/ShioUmiusi/TB-9707F_Ubuntu).
> Back up your own stock Android image before flashing anything.

## Status

Hardware status comes from mainline bring-up unless a separate Armada test is listed.

| Item | State |
|---|---|
| Display 1600x2560@120, ambient brightness | works |
| Touch | works |
| GPU (Adreno 650, Turnip) | works |
| Hardware video decode | works |
| Audio: speakers, jack, microphone | works |
| Haptics (2x AW8697) | works |
| Wi-Fi, Bluetooth | works |
| Sensors (accelerometer, gyro, light) | works |
| Rear camera OV13B10 + GT9768 VCM (libcamera) | works (image quality not tuned) |
| Front camera S5K4H7 | no mainline driver |
| USB-C DP Alt Mode | untested |
| Fast charging (SMB1396 charge pump) | no driver; ~9 V / 1 A |
| Steam / gamescope session | [On-device test](PATCHES.md) confirmed Steam UI, orientation and touch. Games remain untested. |

## Delivery boundary

| Shipped here | Not shipped here |
|---|---|
| kernel `Image` + `y700-dtb` | Steam client, SteamOS image |
| flash script and rollback notes | Proton / FEX runtime binaries |
| component patches and pins (`PATCHES.md`) | armada's bootc / UEFI / OpenABL / dtbloader delivery |
| session bring-up docs | any proprietary Valve component |

The last step (installing the session layer and Steam) is done by the user.

## Component sources

Components taken from armada-os, pinned per import:

| Component | Path | Note |
|---|---|---|
| gamescope patches | `packages/gamescope/patches/` (31) | EDID synthesis (`0002`, `0003`), HDR/gamma22, `drm-lease-v1` |
| gamescope session | `packages/gamescope-session/` | session units and config |
| FEX | `packages/fex/` | x86 library emulation |
| InputPlumber | `packages/inputplumber/` | controller mapping |
| jupiter-hw-support | `packages/jupiter-hw-support/` | TDP/fan interface |
| KDE | `packages/kwin/` | desktop mode (SteamOS desktop is KDE) |

The kernel side does not take armada's 307-patch series (it targets SM8550/8650/8750); patches are selected one at a time.

## Installation

Not available yet. Order: mainline base -> Ubuntu variant releasable -> this repo.

## Going back to Android

Use the stock rescue tool, or flash your backup of `boot_a`, `super`, `dtbo`, `vbmeta` and run `fastboot -w`.
`userdata` needs no backup.

## Disclaimer

- Unofficial project. Not affiliated with or endorsed by Lenovo, Qualcomm or Valve, and not supported by armada-os.
- Installation erases all data, voids the warranty and can leave the device unbootable.
- Provided as is, without warranty of any kind. Use at your own risk.
- No Steam client, Proton or other proprietary Valve binaries are included; obtaining and licensing them is the user's responsibility.
- Prerequisite: an unlocked bootloader (unlocking wipes the device, may void the warranty, and needs an unlock file requested from the vendor's service). Do not flash a locked device.

## Acknowledgements

- [armada-os](https://github.com/armada-os/armada): components and build method
- [armada-tb321fu](https://github.com/enij90/armada-tb321fu): sibling-device port and README structure
- [gamescope](https://github.com/ValveSoftware/gamescope), [FEX-Emu](https://github.com/FEX-Emu/FEX), [InputPlumber](https://github.com/ShadowBlip/InputPlumber)
- [KDE Plasma](https://invent.kde.org/plasma)

## License

Repository docs and scripts: CC-BY-4.0 or GPL-2.0-or-later as stated in file headers; upstream components keep their own licences.

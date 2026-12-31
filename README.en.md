# TB-9707F Armada

[中文](README.md) | [English](README.en.md)

This repository adapts [Armada](https://github.com/armada-os/armada) to the **Lenovo Legion Y700 (2022, TB-9707F)** with Snapdragon 870 and Adreno 650. It integrates Steam Game Mode, KDE, landscape touch, USB G3 controls and the tablet IMU.

> [!WARNING]
> Unlocking the bootloader erases user data. Before flashing, back up personal files and the original `persist` partition off the tablet. It contains device-specific calibration. Never replace it with another tablet's backup.

## Before you start

- This repository contains Armada board support sources. Installation requires a TB-9707F root filesystem, a [matching kernel and boot image](https://github.com/ShioUmiusi/TB-9707F_Mainline) and [device firmware](https://github.com/ShioUmiusi/TB-9707F_Firmware). Do not flash a source archive or OCI image directly to `userdata`.
- **Optional accessory** — The Lenovo Legion G3 controller connects directly over USB-C. Armada works without a controller.
- OSTree deployments and the fallback system share the home directory. Recent changes to saves and settings survive a rollback.

## Known issues

- **If the G3 controller goes to sleep while a game is running, the game may stop receiving input when the controller wakes.** Steam menus still respond to the controller.

## Related documentation

[Game demo notes](docs/demos.en.md) · [Boot and rollback](boot/README.md) · [Upstream components](PATCHES.md)

## Repository layout

| Feature | Files |
| --- | --- |
| Display and touch | The [Gamescope session](packages/gamescope/steam) rotates left to fit the original controller. The [SPI touchscreen change](packages/gamescope/patches/) ties touch coordinates to the internal panel. |
| G3 controller | The [USB bridge](packages/g3/g3.c) and [InputPlumber profile](packages/g3/root/etc/inputplumber/g3.yaml) combine controller input, tablet motion sensors and both motors in one logical controller. |
| Compatibility | [Armada integration](packages/armada/patches/) adds controller selection and automatic FEX profile selection for detected Unity games. |
| Updates | The [boot selector](boot/README.md) handles OSTree deployments and fallback. bootc updates userspace. The [kernel](https://github.com/ShioUmiusi/TB-9707F_Mainline) and boot image update separately. |

## Disclaimer

This community port has no official support from the manufacturers, Valve or Armada. Unlocking wipes data and flashing the wrong image can leave a device unbootable. Back up the device and establish recovery access first. The source tree includes no games, Steam client, Proton binaries or vendor firmware. Users are responsible for licensing and assume the risks.

## Acknowledgements

- [armada-os](https://github.com/armada-os/armada): upstream OS
- [armada-tb321fu](https://github.com/enij90/armada-tb321fu): related tablet port
- [gamescope](https://github.com/ValveSoftware/gamescope), [FEX-Emu](https://github.com/FEX-Emu/FEX), [InputPlumber](https://github.com/ShadowBlip/InputPlumber)
- [KDE Plasma](https://invent.kde.org/plasma)

## License

Repository docs and scripts: CC-BY-4.0 or GPL-2.0-or-later as stated in file headers; upstream components keep their own licences.

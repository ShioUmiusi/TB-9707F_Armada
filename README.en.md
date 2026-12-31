# TB-9707F Armada

[中文](README.md) | [English](README.en.md)

This repository adapts [Armada](https://github.com/armada-os/armada) to the **Lenovo Legion Y700 (2022, TB-9707F)** with Snapdragon 870 and Adreno 650. It integrates Steam Game Mode, KDE, landscape touch, USB G3 controls and the tablet IMU.

## Repository layout

| Feature | Files |
| --- | --- |
| Display and touch | The [Gamescope session](packages/gamescope/steam) rotates left to fit the original controller. The [SPI touchscreen change](packages/gamescope/patches/) ties touch coordinates to the internal panel. |
| G3 controller | The [USB bridge](packages/g3/g3.c) and [InputPlumber profile](packages/g3/root/etc/inputplumber/g3.yaml) combine controller input, tablet motion sensors and both motors in one logical controller. |
| Compatibility | [Armada integration](packages/armada/patches/) adds controller selection and automatic FEX profile selection for detected Unity games. |
| Updates | The [boot selector](boot/README.md) handles OSTree deployments and fallback. bootc updates userspace. The [kernel](https://github.com/ShioUmiusi/TB-9707F_Mainline) and boot image update separately. |

## Game results

**Cyberpunk 2077 built-in benchmark** on the 8 GB tablet while recording.

| Output resolution | Average FPS | Minimum FPS | Maximum FPS |
| --- | ---: | ---: | ---: |
| 960 × 600 | 8.31 | 5.07 | 15.00 |

Valve Proton 11 ARM64, low textures, FSR 2 Performance, ray tracing and frame generation off. We configured 12 GiB of ZRAM and 2 GiB of disk swap and temporarily raised the game swap limit. Results with default settings may differ.

**PATAPON 1+2 REPLAY** was playable with the G3. We encountered crashes during testing. After the G3 wakes, Steam menus sometimes respond while the game ignores input.

## Before installing

Back up your data and the tablet's own persist partition. Source archives, board overlays and OCI images cannot be flashed directly to userdata. Persistent OSTree activation shares the home directory with the fallback root. Switching roots will not undo changes to user files.

## Disclaimer

This community port has no official support from the manufacturers, Valve or Armada. Unlocking wipes data and flashing the wrong image can leave a device unbootable. Back up the device and establish recovery access first. The source tree includes no games, Steam client, Proton binaries or vendor firmware. Users are responsible for licensing and assume the risks.

## Acknowledgements

- [armada-os](https://github.com/armada-os/armada): components and build method
- [armada-tb321fu](https://github.com/enij90/armada-tb321fu): sibling-device port and README structure
- [gamescope](https://github.com/ValveSoftware/gamescope), [FEX-Emu](https://github.com/FEX-Emu/FEX), [InputPlumber](https://github.com/ShadowBlip/InputPlumber)
- [KDE Plasma](https://invent.kde.org/plasma)

## License

Repository docs and scripts: CC-BY-4.0 or GPL-2.0-or-later as stated in file headers; upstream components keep their own licences.

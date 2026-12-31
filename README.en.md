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

## Gameplay recordings

Both demos were recorded under nonstandard conditions. These observations describe the demo sessions only and do not establish a performance or compatibility baseline.

**Cyberpunk 2077** ran its built-in benchmark on the 8 GB tablet while screen recording was active. At an output resolution of 960 × 600, that run averaged **8.31 FPS**, with a minimum of 5.07 FPS and a maximum of 15.00 FPS.

The recording used Valve Proton 11 ARM64, low textures and FSR 2 Performance with ray tracing and frame generation off. We configured 12 GiB of ZRAM and 2 GiB of disk swap and temporarily raised the game's swap limit.

**PATAPON 1+2 REPLAY** footage shows gameplay with the G3 controller. During demo preparation, we encountered crashes and instances where Steam menus responded after the G3 woke up but the game received no input.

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

# TB-9707F Armada

[中文](README.md) | [English](README.en.md)

本仓将 [Armada](https://github.com/armada-os/armada) 适配到 **联想拯救者 Y700（2022，TB-9707F）**。设备采用骁龙 870 和 Adreno 650，板级适配覆盖 Steam 游戏模式、KDE 桌面、横屏触摸、USB G3 手柄与机身六轴。

## 仓库结构

| 功能 | 仓库文件 |
| --- | --- |
| 横屏与触摸 | [Gamescope 会话](packages/gamescope/steam)按原厂手柄安装方向向左旋转。[触摸适配](packages/gamescope/patches/)让内置 SPI 触屏跟随内屏方向。 |
| G3 手柄 | [手柄桥接](packages/g3/g3.c)和 [InputPlumber 配置](packages/g3/root/etc/inputplumber/g3.yaml)将 USB 按键、机身六轴和双马达接入同一个逻辑手柄。 |
| 游戏兼容性 | [Armada 适配](packages/armada/patches/)提供手柄类型选择，并为识别到的 Unity 游戏自动选择 FEX 配置。 |
| 系统更新 | [启动选择器](boot/README.md)管理 OSTree 部署与回退。bootc 更新用户态，[内核](https://github.com/ShioUmiusi/TB-9707F_Mainline)和启动镜像独立更新。 |

## 游戏实测

**《赛博朋克 2077》内置性能测试**，8 GB 机型，同步录屏。

| 输出分辨率 | 平均 FPS | 最低 FPS | 最高 FPS |
| --- | ---: | ---: | ---: |
| 960 × 600 | 8.31 | 5.07 | 15.00 |

使用 Valve Proton 11 ARM64，低纹理，FSR 2 性能模式，关闭光追和帧生成。录制时配置了 12 GiB ZRAM 和 2 GiB 磁盘交换空间，并临时提高了游戏的交换空间上限。默认配置下的表现可能不同。

**《PATAPON 1+2 REPLAY》** 可用 G3 游玩。测试中遇到过游戏崩溃。G3 休眠唤醒后，Steam 菜单有时能响应按键，游戏内却没有输入。

## 安装前须知

请先备份个人数据和本机的 persist 分区。源码包、板级归档与 OCI 镜像均不能直接刷入 userdata。OSTree 部署与回退根共用家目录，切回旧根不会撤销对用户文件的修改。

## 风险提示

社区移植，与设备厂商、Valve 及 Armada 上游无官方支持关系。解锁会清空数据，错误刷写可能导致设备无法启动。请先备份并确认恢复条件。源码仓不附带游戏、Steam 客户端、Proton 或厂商固件。使用者自行负责授权与风险。

## 致谢

- [armada-os](https://github.com/armada-os/armada)：组件来源与构建方式
- [armada-tb321fu](https://github.com/enij90/armada-tb321fu)：同产品线移植参考与 README 结构
- [gamescope](https://github.com/ValveSoftware/gamescope)、[FEX-Emu](https://github.com/FEX-Emu/FEX)、[InputPlumber](https://github.com/ShadowBlip/InputPlumber)
- [KDE Plasma](https://invent.kde.org/plasma)

## 许可

本仓文档与脚本：CC-BY-4.0 或 GPL-2.0-or-later（按文件头）；上游组件保持各自许可。

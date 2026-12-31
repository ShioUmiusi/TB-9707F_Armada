# TB-9707F Armada

[中文](README.md) | [English](README.en.md)

本仓将 [Armada](https://github.com/armada-os/armada) 适配到 **联想拯救者 Y700（2022，TB-9707F）**。设备采用骁龙 870 和 Adreno 650，板级适配覆盖 Steam 游戏模式、KDE 桌面、横屏触摸、USB G3 手柄与机身六轴。

> [!WARNING]
> 解锁引导程序会清空数据。刷机前请将个人文件和本机原厂 `persist` 分区备份到其他设备。`persist` 包含本机独有的校准数据，切勿用其他平板的备份覆盖。

## 使用前须知

- 本仓提供 Armada 的板级适配源码。安装需要适用于 TB-9707F 的根文件系统、[配套内核与启动镜像](https://github.com/ShioUmiusi/TB-9707F_Mainline)以及[设备固件](https://github.com/ShioUmiusi/TB-9707F_Firmware)。源码压缩包和 OCI 镜像不能直接写入 `userdata`。
- **可选配件**　联想拯救者游戏手柄 G3 通过 USB-C 直连平板。无需连接手柄即可使用 Armada。
- OSTree 部署与回退系统共用 home 目录。切回旧系统时，存档和个人设置也会保留最近的修改。

## 已知问题

- **G3 手柄在游戏运行期间休眠后，唤醒时可能出现游戏内输入失效。** 此时手柄仍能操作 Steam 菜单，但当前游戏收不到按键。

## 相关文档

[游戏演示说明](docs/demos.md) · [启动与回退](boot/README.md) · [上游组件](PATCHES.md)

## 仓库结构

| 功能 | 仓库文件 |
| --- | --- |
| 横屏与触摸 | [Gamescope 会话](packages/gamescope/steam)按原厂手柄安装方向向左旋转。[触摸适配](packages/gamescope/patches/)让内置 SPI 触屏跟随内屏方向。 |
| G3 手柄 | [手柄桥接](packages/g3/g3.c)和 [InputPlumber 配置](packages/g3/root/etc/inputplumber/g3.yaml)将 USB 按键、机身六轴和双马达接入同一个逻辑手柄。 |
| 游戏兼容性 | [Armada 适配](packages/armada/patches/)提供手柄类型选择，并为识别到的 Unity 游戏自动选择 FEX 配置。 |
| 系统更新 | [启动选择器](boot/README.md)管理 OSTree 部署与回退。bootc 更新用户态，[内核](https://github.com/ShioUmiusi/TB-9707F_Mainline)和启动镜像独立更新。 |

## 风险提示

社区移植，与设备厂商、Valve 及 Armada 上游无官方支持关系。解锁会清空数据，错误刷写可能导致设备无法启动。请先备份并确认恢复条件。源码仓不附带游戏、Steam 客户端、Proton 或厂商固件。使用者自行负责授权与风险。

## 致谢

- [armada-os](https://github.com/armada-os/armada)：上游系统
- [armada-tb321fu](https://github.com/enij90/armada-tb321fu)：同系列设备移植参考
- [gamescope](https://github.com/ValveSoftware/gamescope)、[FEX-Emu](https://github.com/FEX-Emu/FEX)、[InputPlumber](https://github.com/ShadowBlip/InputPlumber)
- [KDE Plasma](https://invent.kde.org/plasma)

## 许可

本仓文档与脚本：CC-BY-4.0 或 GPL-2.0-or-later（按文件头）；上游组件保持各自许可。

# TB-9707F Armada

[中文](README.md) | [English](README.en.md)

联想拯救者 Y700（2022，TB-9707F，SM8250-AC）的游戏会话移植层。
上游：[armada-os](https://github.com/armada-os/armada)（SteamOS 风格 ARM 掌机发行版）。

> [!WARNING]
> 目前是 bring-up，**本仓没有可刷镜像**。平台半边在 [TB-9707F_Mainline](https://github.com/ShioUmiusi/TB-9707F_Mainline) 与 [TB-9707F_Ubuntu](https://github.com/ShioUmiusi/TB-9707F_Ubuntu)。
> 刷机前必须自行备份原厂 Android 镜像。

## 状态

除单独注明的实测项，其余硬件状态来自主线 bring-up。

| 项目 | 状态 |
|---|---|
| 显示 1600×2560@120、环境光亮度 | 可用 |
| 触摸 | 可用 |
| GPU（Adreno 650，Turnip） | 可用 |
| 视频硬解 | 可用 |
| 音频：扬声器、耳机孔、麦克风 | 可用 |
| 震动（2× AW8697） | 可用 |
| Wi-Fi、蓝牙 | 可用 |
| 传感器（加速度、陀螺、光感） | 可用 |
| 后摄 OV13B10 + GT9768 VCM（libcamera） | 可用（画质未调） |
| 前摄 S5K4H7 | 无主线驱动 |
| USB-C DP Alt Mode | 未测 |
| 快充（SMB1396 电荷泵） | 无驱动；充电约 9 V / 1 A |
| Steam / gamescope 会话 | [实机验证](PATCHES.md)进入 Steam、方向及触摸。游戏兼容性待测 |

## 交付边界

| 本仓提供 | 本仓不提供 |
|---|---|
| 内核 `Image` + `y700-dtb` | Steam 客户端、SteamOS 镜像 |
| 刷机脚本与回滚说明 | Proton / FEX 运行库二进制 |
| 组件补丁与版本锚点（`PATCHES.md`） | armada 的 bootc / UEFI / OpenABL / dtbloader 交付机制 |
| 会话层 bring-up 文档 | 任何 Valve 专有组件 |

最后一步（安装会话层与 Steam）由用户自行完成。

## 组件来源

来自 armada-os 的组件，逐项记录上游 commit：

| 组件 | 路径 | 说明 |
|---|---|---|
| gamescope 补丁 | `packages/gamescope/patches/`（31 个） | EDID 合成（`0002`、`0003`）、HDR/gamma22、`drm-lease-v1` |
| gamescope session | `packages/gamescope-session/` | 会话单元与配置 |
| FEX | `packages/fex/` | x86 库模拟 |
| InputPlumber | `packages/inputplumber/` | 手柄映射 |
| jupiter-hw-support | `packages/jupiter-hw-support/` | TDP/风扇接口 |
| KDE | `packages/kwin/` | 桌面模式（SteamOS 桌面是 KDE） |

内核侧不使用 armada 的 307 个补丁整体序列（目标是 SM8550/8650/8750），只按需逐条取。

## 安装

暂不可用。顺序：主线底座 → Ubuntu 变体可发布 → 本仓。

## 回退到 Android

使用原厂 rescue 工具恢复；或按备份自行刷回 `boot_a`、`super`、`dtbo`、`vbmeta` 等分区，再 `fastboot -w`。
`userdata` 无需备份。

## 免责声明

- 本项目非官方，与联想（Lenovo）、高通（Qualcomm）、Valve 均无隶属或背书关系，也不受 armada-os 支持。
- 安装会清空设备数据，并使保修失效；可能导致设备无法开机。
- 软件按「现状」提供，不附带任何明示或暗示担保；使用风险由使用者承担。
- 不随附 Steam 客户端、Proton 或任何 Valve 专有二进制；获取与合规由使用者负责。
- 设备前提：bootloader 必须已解锁（解锁会清空数据、可能失去保修，且需在 Android 侧申请解锁文件）；未解锁的设备不要尝试刷写。

## 致谢

- [armada-os](https://github.com/armada-os/armada)：组件来源与构建方式
- [armada-tb321fu](https://github.com/enij90/armada-tb321fu)：同产品线移植参考与 README 结构
- [gamescope](https://github.com/ValveSoftware/gamescope)、[FEX-Emu](https://github.com/FEX-Emu/FEX)、[InputPlumber](https://github.com/ShadowBlip/InputPlumber)
- [KDE Plasma](https://invent.kde.org/plasma)

## 许可

本仓文档与脚本：CC-BY-4.0 或 GPL-2.0-or-later（按文件头）；上游组件保持各自许可。

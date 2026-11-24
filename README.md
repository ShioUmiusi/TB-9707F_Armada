# armada-TB-9707F — SteamOS-like game session for the Lenovo Y700 (TB-9707F / SM8250-AC)

Variant **B** of the TB-9707F release. Not a distro: this repo carries only the
platform half plus the component pins needed to assemble a SteamOS-like session on
top of it. The Steam client, Proton and the session image stay the user's to fetch.

Upstream component source: **armada-os** ("SteamOS-like Linux for ARM handhelds",
<https://github.com/armada-os/armada>) — open source, already targets SM8250-class
handhelds. Local read-only checkout for reference: `.ref/armada-os/` in the dev tree
(never import files from there without recording the source commit).

## Boundary (why this repo is not a release of Valve software)

| We ship | We do not ship |
|---|---|
| kernel `Image` + `y700-dtb` (from `../kernel/`) | Steam client / SteamOS image |
| flash script + rollback notes | Proton / FEX runtime binaries |
| component patches (gamescope, kernel subset) with pins | armada's bootc / UEFI / OpenABL / dtbloader delivery |
| docs: session bring-up, known traps | third-party firmware |

The last step (install the session layer + Steam) is performed by the user. That keeps
this repo a bring-up kit, not a redistribution.

## Component inventory available from armada-os

Counted from `.ref/armada-os/` on 2026-11-24:

| Component | Path in armada-os | Size | Notes |
|---|---|---|---|
| gamescope patches | `packages/gamescope/patches/` | 31 patches | EDID synthesis for edgeless internal panels (`0002`), display profiles (`0003`), HDR/gamma22 composition (`0004`–`0006`, `0010`), `drm-lease-v1` (`0011`–`0016`), `steamcompmgr` appid focus (`0001`) — the EDID/lease set is what an internal-panel handheld needs |
| kernel patch series | `packages/kernel/patches/` | 307 patches | do **not** take wholesale: our SoC is SM8250, armada targets 8550/8650/8750. Take only display/DPU/DSI items that apply, one at a time, each with `git am` proof |
| gamescope session | `packages/gamescope-session/` | — | session units + config |
| gamescope session (Steam) | `packages/gamescope-session-steam/` | — | user-side step; we only ship the bring-up, not Valve bits |
| FEX | `packages/fex/`, `packages/fex-rootfs-archlinux/` | — | x86 emulation for Steam libraries |
| inputplumber | `packages/inputplumber/` | — | controller/gamepad mapping daemon |
| jupiter-hw-support | `packages/jupiter-hw-support/` | — | SteamOS hardware quirks (TDP, fan curves) |
| kwin | `packages/kwin/` | — | KDE session for desktop mode; SteamOS desktop is KDE, **not** GNOME |
| hexagonrpc | `packages/hexagonrpc/` | — | same daemon family we already use for sensors |
| armada-ssc | `packages/armada-ssc/` | — | sensor stack |
| armada-splash / logos / rgb | `packages/armada-*` | — | branding; optional, not needed for bring-up |

## What the Y700 side must provide

1. `msm` + DSI panel + DRM lease working (gamescope talks DRM directly; already
   proven on this board: `vkmark --winsys kms` → 13/13 scenes at 120 Hz).
2. `y700-dtb` from `../kernel/` — the panel timing and EDID-less internal panel are
   board facts, not something armada can supply.
3. TDP/thermal hooks: our zones are documented in `../docs/04-hardware/thermal-zones-semantics.md`;
   `jupiter-hw-support` expects a SteamOS-shaped interface, so the mapping is ours to write.
4. Charging path: SMB1396 has no mainline driver yet — a session that draws 15 W while
   charging will hit the same thermal wall documented in `../docs/04-hardware/charge-pump-chain.md`.

## Status

Skeleton (2026-11-24). No code imported yet. Next step is decided by the roadmap order:
kernel/userspace base first, this repo after the Ubuntu variant is releasable.

## Rules that apply here

Same release discipline as the sibling repos: nothing lands unverified; component
imports record the upstream pin (URL + commit) in `PATCHES.md`; no host firmware;
no Valve binaries.

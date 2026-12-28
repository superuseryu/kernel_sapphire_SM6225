![Seiran Kernel](assets/banner.webp)

# Seiran Kernel

### Automated GKI kernel builds for the Xiaomi Redmi Note 13 4G / NFC

**Seiran** builds a custom kernel for **sapphire / sapphiren** (Redmi Note 13 4G / NFC, Snapdragon 685): an `android16-6.12` base carrying the sapphire device work plus Seiran's own feature commits — BORE, Vorpal, AEGIS, le9uo, MGLRU, tiered ZRAM, BBRv3, MPTCP, Droidspaces — with fully automated build, packaging, and releases via GitHub Actions.

![Device](https://img.shields.io/badge/Device-sapphire%20%2F%20sapphiren-blue?style=flat-square)
![Kernel](https://img.shields.io/badge/Kernel-GKI_6.12-blue?style=flat-square)
![License](https://img.shields.io/badge/License-GPL--2.0-lightgrey?style=flat-square)

![KernelSU--Next](https://img.shields.io/badge/KernelSU--Next-supported-success?style=flat-square)
![SukiSU--Ultra](https://img.shields.io/badge/SukiSU--Ultra-supported-success?style=flat-square)
![NoKSU](https://img.shields.io/badge/NoKSU-vanilla-success?style=flat-square)
![SUSFS](https://img.shields.io/badge/SUSFS-integrated-success?style=flat-square)
![Droidspaces](https://img.shields.io/badge/Droidspaces-supported-success?style=flat-square)

> [!WARNING]
> Personal project. Tested on my own device only. Flash at your own risk.

## Table of Contents

- [Device Specifications](#device-specifications)
- [Variants](#variants)
- [Features](#features)
- [Quick Start](#quick-start)
- [Docs](#docs)
- [Community](#community)
- [Donations](#donations)
- [License](#license)

---

## Device Specifications

| Item | Detail |
|---|---|
| Device | Xiaomi Redmi Note 13 4G / Redmi Note 13 NFC |
| Codename | `sapphire` / `sapphiren` |
| Chipset | Qualcomm Snapdragon 685 (SM6225), 6 nm |
| CPU | Octa-core Kryo 265 — 4×2.8 GHz Gold (A73) + 4×1.9 GHz Silver (A53) |
| GPU | Adreno 610 |
| Kernel base | `android16-6.12` GKI base — Linux 6.12.123 |
| Kernel source | [superuseryu/kernel_xiaomi_sm6225](https://github.com/superuseryu/kernel_xiaomi_sm6225) @ branch `6.12` |
| Toolchain | Neutron Clang 24 (LLVM) · Thin LTO |
| Config | `gki_defconfig` + Seiran feature commits |
| Packaging | AnyKernel3 — per-variant ZIPs + AIO ZIP, ED25519-signed |
| Root managers | KernelSU-Next / SukiSU-Ultra / NoKSU (vanilla) · SUSFS on KSU variants |
| Android | 13 and up — pick by root method, not ROM version |
| Extras | Droidspaces-ready · `seiran-core` module (Seiran app Tune UI + thermal cap lift) |

---

## Variants

| Variant | Root | Extras |
|---|---|---|
| **GKI-Ksun** | KernelSU-Next + SUSFS | Baseband Guard |
| **GKI-SukiSU** | SukiSU-Ultra + SUSFS | — |
| **GKI-NoKSU** | Vanilla | — |

All variants ship in every release. See [docs/variants.md](docs/variants.md) for build details.

---

## Features

- **Scheduler** — [BORE 7.0.0](https://github.com/firelzrd/bore-scheduler) + CASS / prefer_silver, EEVDF fastpath fixes, WALT early-migration tuning
- **CPU / idle** — [Vorpal 3.0](https://github.com/Steambot12/Templar-Kernel-GKI-5.10) cpufreq with integrated thermal PI controller, [AEGIS](https://github.com/Steambot12/Templar-Kernel-GKI-5.10) v0.3 cpuidle governor, Reflex schedutil latency hooks
- **Memory** — MGLRU forced on, [le9uo](https://github.com/firelzrd/le9uo) workingset protection, 4 GiB ZRAM with `lz4kdr` default and tiered recompression, zstd 1.6.0
- **I/O** — ADIOS multi-queue scheduler
- **Network** — BBRv3 default (+ ROCCET / Westwood, switchable from the Seiran app), FQ qdisc, MPTCP (Multipath TCP) enabled
- **Security / stability** — recent LTS CVE fixes, Boeffla wakelock blocker, kABI-safe against vendor modules
- **Other** — Thin LTO, HZ=300, ntsync, arm64 memcmp optimization for SM6225, Droidspaces support out of the box

Full list: [docs/features.md](docs/features.md)

---

## Quick Start

1. Download ZIP from [Releases](../../releases)
2. Flash via OrangeFox / TWRP
3. Reboot

> Using **Magisk**? Re-patch boot image after flashing.

---

## Docs

- [Features](docs/features.md)
- [Variants](docs/variants.md)
- [Installation](docs/installation.md)
- [CI / Fork Setup](docs/ci.md)
- [About](docs/about.md)
- [Credits](docs/credits.md)
- [Notices](app/NOTICE.md)

---

## Community

<div align="center">

[![Telegram](https://img.shields.io/badge/Telegram-%40home__yu__chat-2CA5E0?style=for-the-badge&logo=telegram&logoColor=white)](https://t.me/home_yu_chat)

</div>

Questions, issues, or feedback? [t.me/home_yu_chat](https://t.me/home_yu_chat) is the fastest way to reach me.

---

## Donations

> [!IMPORTANT]
> **Kind note:** A donation is truly just a gift - not a payment for support, features, or priority. It doesn't unlock anything extra and doesn't change how I help you; everyone gets the same support whether you donate or not. Think of it as a kind "thank you" to help keep development going - not a transaction. Never feel obligated.

- Ko-fi: [ko-fi.com/superuseryu](https://ko-fi.com/superuseryu)
- SociaBuzz: [sociabuzz.com/superuseryu](https://sociabuzz.com/superuseryu/tribe)

---

## License

Unless noted otherwise, this repository is under the GNU GPL v2 (see [LICENSE](LICENSE)).

The Android app in `app/` is licensed under the Apache License 2.0 (see [app/LICENSE](app/LICENSE)), Copyright 2026 yurika-sudo. Third-party assets keep their own licenses, see [app/NOTICE.md](app/NOTICE.md).

The banner image and the contributor avatars are not covered by these licenses. They remain the property of their owners and can be removed on request, see the same file.

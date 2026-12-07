# Features

## Core Features

**Base**
- `android13-5.15-lts` (Linux 5.15.227) AOSP LTS base, tracking the `lineage-23.2` branch of [ximi685-ad-development/kernel_xiaomi_sm6225](https://github.com/ximi685-ad-development/kernel_xiaomi_sm6225)
- Recent LTS security work included in the base: xfrm_state refcount/UAF fix in skb_ext COW, TCP CA module refcount underflow fix, spurious-RST SYN_RECV race fix, USB gadget composite `w_index` OOB and f_ncm use-after-free fixes, `msync()` length overflow fix

**Scheduler**
- [BORE 7.0.0](https://github.com/firelzrd/bore-scheduler) - burst-oriented response enhancer with sleep credit, slice protection, and live-penalty inheritance (GKI KABI-safe)
- CASS - Capacity Aware Superset Scheduler
- prefer_silver - silver-cluster affinity layer on top of CASS
- EEVDF single-task pick fastpath and capacity-inversion detection fixes
- Battery-oriented tuning: WALT early-migration thresholds, `sched_nr_migrate`, `watermark_scale_factor`, `vm_swappiness`, yield ratelimit, LIFO wait accept

**Memory**
- MGLRU forced on (`CONFIG_LRU_GEN_ENABLED=y`)
- [le9uo](https://github.com/firelzrd/le9uo) workingset protection
- ZRAM multi-comp + zram-ir tiered recompression with huge/idle-page recompression - requires [Seiran Core](#seiran-core-module)
- zstd upgraded to v1.5.7, with the `zstdn` sysfs knob
- ZRAM deadlock and kcompressd race fixes, 4 GiB ZRAM

**I/O**
- ADIOS (Adaptive Deadline I/O Scheduler) multi-queue scheduler

**CPU governor / idle**
- [Vorpal](https://github.com/Steambot12/Templar-Kernel-GKI-5.10) v2.4 cpufreq governor with the Seiran Thermal Guard (per-stage thermal capping with hysteresis, `thermal_guard`/`thermal_cap_pct` sysfs)
- [AEGIS](https://github.com/Steambot12/Templar-Kernel-GKI-5.10) v0.3 utilization-aware cpuidle governor
- Reflex schedutil latency hooks for DL/RT/iowait and boosted tasks

**Network**
- BBRv3 + Westwood TCP congestion control · FQ default qdisc (CAKE / PIE also available)
- TCP write buffer increased to 16MB
- hrtimer slack coalescing capped so frame/burst pacing keeps exact deadlines

**Binder / IPC**
- Binder page installation outside of locks with preallocated buffers, and the shared boundary-page installation race fix

**Security / stability**
- CVE-2026-43499 rtmutex ghostlock UAF fix
- CVE-2026-64560 posix CPU timers UAF fix
- Boeffla wakelock blocker with serialized sysfs updates and BT transport locks left unblocked

**Other**
- Thin LTO
- HZ=300
- kbuild modpost/kallsyms speedup
- ntsync (Wine/Proton sync primitives)
- arm64 memcmp optimization for Snapdragon 685
- DRM/mi_disp, NFC, WLAN HDD, CMN MLME logspam filtering
- Droidspaces support (see below)

---

## Seiran Core Module

> [!CAUTION]
> **Required - no exceptions.** Without this module, ZRAM will not work at all - `zram0` won't come up, swap won't run, and RAM management will be worse than stock.

The kernel ZIP alone is not enough. `CONFIG_ZRAM=m` means `zram.ko`/`zsmalloc.ko` are loadable modules, not baked into the kernel image. Seiran Core is the KSU/Magisk module that loads them.

**What it does:** loads `zram.ko` + `zsmalloc.ko` with multi-comp + zram-ir tiered recompression, then sets ADIOS as I/O scheduler and Vorpal as cpufreq governor at `post-fs-data`. The kernel command line selects the AEGIS cpuidle governor.

**Download:**
- **GitHub Release:** `seiran-core.zip` attached alongside the kernel ZIP.
- **Telegram:** [t.me/tmplogchat](https://t.me/tmplogchat)

**Install:** requires a module manager (KSU/Magisk). Install from the Modules tab - do not flash from recovery.
- **NoKSU:** root first via Magisk or KSU-Next/SukiSU-Ultra, then install from there.

> [!NOTE]
> Universal - works across all variants (GKI × KSU-Next/SukiSU-Ultra/NoKSU).

---

## Droidspaces Support

This kernel ships with full [Droidspaces](https://github.com/ravindu644/Droidspaces-OSS) container support out of the box.

Enabled configs: `SYSVIPC` · `IPC_NS` · `PID_NS` · `POSIX_MQUEUE` · `DEVTMPFS` · Netfilter extras

kABI fix applied to prevent vendor module crashes on boot.

> [!CAUTION]
> Droidspaces isn't compatible with SuSFS. Disable SuSFS before using Droidspaces.

Confirmed working on sapphire - see [community-supported devices](https://github.com/ravindu644/Droidspaces-OSS/blob/main/Documentation/community-supported-devices.md).

---

## Upstream Update Tracking

The source update check tracks the HEAD commit of the branches the build actually uses: `dev-susfs` for KernelSU-Next, `builtin` for SukiSU Nova, and `gki-android13-5.15` for SUSFS. SukiSU Nova now lives on the Forgejo instance as `shirkneko/SukiSU`; the old GitHub repository redirects to `SukiSU-Nova/SukiSU-Nova`. The SukiSU repository, branch, and exact ref can be overridden per build, while tag names remain informational.

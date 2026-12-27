# Features

## Core Features

**Base**
- `android16-6.12` (Linux 6.12.123) GKI base, tracking the `6.12` branch of [superuseryu/kernel_xiaomi_sm6225](https://github.com/superuseryu/kernel_xiaomi_sm6225)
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
- ZRAM multi-comp tiered recompression (huge/idle-page) with the `zram_recomp_immediate` sysctl, built into the kernel (`CONFIG_ZRAM=y`) - no module needed
- zstd upgraded to v1.6.0, plus `zstdn` and `zstdn_o` sysfs knobs
- ZRAM deadlock and kcompressd race fixes, 4 GiB ZRAM, `lz4kdr` compiled as the default compression (`CONFIG_ZRAM_DEF_COMP="lz4kdr"`)

**I/O**
- ADIOS (Adaptive Deadline I/O Scheduler) multi-queue scheduler

**CPU governor / idle**
- [Vorpal](https://github.com/Steambot12/Templar-Kernel-GKI-5.10) v3.0 cpufreq governor with an integrated thermal PI controller (smooth ease-out toward 44 C, per-cluster floors, anti-whip-saw policy->max filter)
- [AEGIS](https://github.com/Steambot12/Templar-Kernel-GKI-5.10) v0.3 utilization-aware cpuidle governor
- Reflex schedutil latency hooks for DL/RT/iowait and boosted tasks

**Network**
- BBRv3 (default) + ROCCET + Westwood TCP congestion control, switchable from the Seiran app Tune tab · FQ default qdisc (CAKE / PIE also available)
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

> [!NOTE]
> **Recommended.** ZRAM is built into the kernel (`CONFIG_ZRAM=y`) and works without the module - the module adds the Seiran app, boot-time re-apply of your saved Tune picks, and the thermal cap lift.

**What it does:** ships the [Seiran app](#) (Tune UI: cpufreq/cpuidle/I-O scheduler/TCP CC/zram), re-applies your saved picks at boot after the ROM's own init writes (governor, I/O scheduler, zram primary, TCP CC), and lifts the MIUI thermal cold-cap so the big cluster reaches its full frequency.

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

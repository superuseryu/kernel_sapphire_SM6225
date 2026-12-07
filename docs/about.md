# About

**Seiran Kernel** is a personal automated kernel project for the Redmi Note 13 4G/NFC (sapphire / sapphiren) - Snapdragon 685 / SM6225.

Built and maintained by **superuseryu** as a learning project that somehow ended up on Google.

---

## Why

Stock kernels are fine. Custom kernels are fun. Automated builds are better.

This started as a way to learn kernel building properly - CI/CD, KSU/SUSFS integration, and upstream tracking. It's still a personal project, tested on my own device. If it works for you too, great.

---

## Stack

- Kernel: `lineage-23.2` branch of [ximi685-ad-development/kernel_xiaomi_sm6225](https://github.com/ximi685-ad-development/kernel_xiaomi_sm6225) - `android13-5.15-lts` (Linux 5.15.227) with the sapphire device work from Angelpro09xd, Liekoo (Lineage 23.2), Cyber Knight (KProfiles), saroj-nokia, and s-k-y.e
- Root: KernelSU-Next / SukiSU-Ultra / NoKSU
- SUSFS for filesystem spoofing
- CI/CD: GitHub Actions - fully automated build, package, release, notify
- Built with: too much caffeine and a lot of help from **Claude (Anthropic)** for CI debugging and docs

---

## Support

This is a personal project. You assume all risk by flashing this kernel.

**Before asking for help:**
- Have a PC available
- Speak English (minimal fluency required)
- Be prepared to respond quickly - slow replies get dropped
- Check [installation troubleshooting](installation.md) first

Reach out: DM [@superuseryu](https://t.me/home_yu_chat) via Telegram. If there's no quick response or feedback, support ends there. That's not being rude - it's time management.

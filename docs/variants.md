# Variants

| Variant | Source | Root | Extras |
|---------|--------|------|--------|
| GKI-Ksun | AOSP LTS | KernelSU-Next + SUSFS | BBG |
| GKI-SukiSU | AOSP LTS | SukiSU-Ultra + SUSFS | - |
| GKI-NoKSU | AOSP LTS | Vanilla | - |

**Source:** the `lineage-23.2` branch of
[ximi685-ad-development/kernel_xiaomi_sm6225](https://github.com/ximi685-ad-development/kernel_xiaomi_sm6225)
- `android13-5.15-lts` (Linux 5.15.227) with the sapphire device work from
Angelpro09xd, Liekoo (Lineage 23.2), Cyber Knight (KProfiles), saroj-nokia, and s-k-y.e,
plus Seiran's own feature commits on top.

**Supported Android versions:** the GKI variants target Android 15+ ROMs.

---

## Build Details

| | GKI |
|--|-----|
| Source | `ximi685-ad-development/kernel_xiaomi_sm6225` |
| Branch | `lineage-23.2` (tracks `android13-5.15-lts`, 5.15.227) |
| Config fragment | - |
| Toolchain | Neutron Clang 24 |
| LTO | Thin |

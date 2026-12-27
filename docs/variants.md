# Variants

| Variant | Source | Root | Extras |
|---------|--------|------|--------|
| GKI-Ksun | AOSP LTS | KernelSU-Next + SUSFS | BBG |
| GKI-SukiSU | AOSP LTS | SukiSU-Ultra + SUSFS | - |
| GKI-NoKSU | AOSP LTS | Vanilla | - |

**Source:** the `6.12` branch of
[superuseryu/kernel_xiaomi_sm6225](https://github.com/superuseryu/kernel_xiaomi_sm6225)
- `android16-6.12` (Linux 6.12.123) carrying the sapphire device work plus
Seiran's own feature commits on top.

**Supported Android versions:** the GKI variants target Android 15+ ROMs.

---

## Build Details

| | GKI |
|--|-----|
| Source | `superuseryu/kernel_xiaomi_sm6225` |
| Branch | `6.12` (tracks `android16-6.12`, 6.12.123) |
| Config fragment | - |
| Toolchain | Neutron Clang 24 |
| LTO | Thin |

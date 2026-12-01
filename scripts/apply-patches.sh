#!/usr/bin/env bash
# apply-patches.sh - apply patches from patches/ folder + WildKernels patches
# env: SOURCE_TYPE, KSU_TYPE, BUILD_TYPE, KERNEL_SRC, DEFCONFIG
set -e

: "${KERNEL_SRC:?}"
: "${SOURCE_TYPE:?}"
: "${KSU_TYPE:?}"
: "${BUILD_TYPE:-stable}"
: "${WORK_DIR:=$GITHUB_WORKSPACE}"

source /tmp/apply_patch.sh
cd "$KERNEL_SRC"

# WildKernels patches
echo "=== Applying upstream optimization patches ==="
BASE="https://raw.githubusercontent.com/WildKernels/kernel_patches/refs/heads/main/common"

apply_patch "$BASE/ntsync/ntsync_base.patch"                       "ntsync_base"
apply_patch "$BASE/ntsync/ntsync_compat_android13-5.15.patch"      "ntsync_compat_android13-5.15"
python3 "$WORK_DIR/scripts/ntsync-compat.py" "$KERNEL_SRC"
apply_patch "$BASE/IPv6_NAT_FIX.patch"                             "IPv6_NAT_FIX"
apply_patch "$BASE/add_limitation_scaling_min_freq.patch"          "add_limitation_scaling_min_freq"
apply_patch "$BASE/add_timeout_wakelocks_globally.patch"           "add_timeout_wakelocks_globally"
apply_patch "$BASE/adjust_cpu_scan_order.patch"                    "adjust_cpu_scan_order"
apply_patch "$BASE/avoid_extra_s2idle_wake_attempts.patch"         "avoid_extra_s2idle_wake_attempts"
apply_patch "$BASE/clear_page_16bytes_align.patch"                 "clear_page_16bytes_align"
apply_patch "$BASE/disable_cache_hot_buddy.patch"                  "disable_cache_hot_buddy"
apply_patch "$BASE/f2fs_reduce_congestion.patch"                   "f2fs_reduce_congestion"
apply_patch "$BASE/file_struct_8bytes_align.patch"                 "file_struct_8bytes_align"
apply_patch "$BASE/increase_ext4_default_commit_age.patch"         "increase_ext4_default_commit_age"
apply_patch "$BASE/increase_sk_mem_packets.patch"                  "increase_sk_mem_packets"
apply_patch "$BASE/int_sqrt.patch"                                 "int_sqrt"
apply_patch "$BASE/mem_opt_prefetch.patch"                         "mem_opt_prefetch"
apply_patch "$BASE/optimized_mem_operations.patch"                 "optimized_mem_operations"
apply_patch "$BASE/re_write_limitation_scaling_min_freq.patch"     "re_write_limitation_scaling_min_freq"
apply_patch "$BASE/reduce_cache_pressure.patch"                    "reduce_cache_pressure"
apply_patch "$BASE/reduce_freeze_timeout.patch"                    "reduce_freeze_timeout"
apply_patch "$BASE/reduce_gc_thread_sleep_time.patch"              "reduce_gc_thread_sleep_time"
apply_patch "$BASE/silence_irq_cpu_logspam.patch"                  "silence_irq_cpu_logspam"
apply_patch "$BASE/silence_system_logspam.patch"                   "silence_system_logspam"
apply_patch "$BASE/unicode_bypass_fix_6.1-.patch"                  "unicode_bypass_fix_6.1-"
apply_patch "$BASE/use_unlikely_wrap_cpufreq.patch"                "use_unlikely_wrap_cpufreq"

# Patch roles:
#   patches/testing/    - applied only for BUILD_TYPE=testing
echo "=== Applying local patches ==="
PATCHES_DIR="$WORK_DIR/patches"

LOCAL_APPLIED=0
LOCAL_SKIPPED=0
LOCAL_FAILED=0

apply_local_patch() {
  local patch="$1" name="$2" output
  output="$(apply_patch "$patch" "$name")"
  printf '%s\n' "$output"
  case "$output" in
    "[FAIL] "*) LOCAL_FAILED=$((LOCAL_FAILED + 1)) ;;
    "[OK] "*) LOCAL_APPLIED=$((LOCAL_APPLIED + 1)) ;;
    "[SKIP] "*) LOCAL_SKIPPED=$((LOCAL_SKIPPED + 1)) ;;
    *) LOCAL_FAILED=$((LOCAL_FAILED + 1)) ;;
  esac
}

# Skipped by default: the RTL8188GU wifi dongle driver is not needed for the
# target devices and the patch is very large, so it only slows the build.
SKIP_PATCHES="rtl8188gu-driver-5.15-sapphire"


# ntsync-compat: the SUSFS ntsync source selects its code path from
# LINUX_VERSION_CODE, so the rewrite must run AFTER the spoof patch is in.
# It is needed for every source type and no-ops on an unspoofed tree.
python3 "$WORK_DIR/scripts/ntsync-compat.py" "$KERNEL_SRC"

# Source-type patches
echo "=== Applying $SOURCE_TYPE-specific patches ==="
if [ -d "$PATCHES_DIR/${SOURCE_TYPE}-only" ]; then
  for PATCH in "$PATCHES_DIR/${SOURCE_TYPE}-only"/*.patch; do
    [ -f "$PATCH" ] || continue
    apply_local_patch "$PATCH" "$(basename "$PATCH" .patch)"
  done
fi

# Testing patches
if [ "$BUILD_TYPE" = "testing" ]; then
  echo "=== Applying testing patches ==="
  if [ -d "$PATCHES_DIR/testing" ]; then
    for PATCH in "$PATCHES_DIR/testing"/*.patch; do
      [ -f "$PATCH" ] || continue
      apply_local_patch "$PATCH" "$(basename "$PATCH" .patch)"
    done
  fi
fi

echo "[OK] local patches: $LOCAL_APPLIED applied, $LOCAL_SKIPPED skipped, $LOCAL_FAILED failed"
if [ "$LOCAL_FAILED" -gt 0 ]; then
  echo "[ERROR] $LOCAL_FAILED local patch(es) failed to apply - see the [FAIL] lines above (set APPLY_PATCHES_STRICT=0 to continue anyway)"
  [ "${APPLY_PATCHES_STRICT:-1}" = "0" ] || exit 1
else
  echo "[OK] All patches applied"
fi

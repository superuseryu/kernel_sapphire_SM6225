#!/usr/bin/env bash
# build.sh — OSS kernel build
# env: SOURCE_TYPE, KSU_TYPE, DEFCONFIG, VARIANT, KERNEL_SRC, WORK_DIR, CLANG_DIR
set -e

: "${SOURCE_TYPE:?}"
: "${KERNEL_SRC:?}"
: "${WORK_DIR:?}"
: "${DEFCONFIG:?}"
: "${CLANG_DIR:?}"

OUT_DIR="${WORK_DIR}/out"
START=$(date +%s)

export KBUILD_BUILD_USER="${KBUILD_BUILD_USER:-superuseryu}"
export KBUILD_BUILD_HOST="${KBUILD_BUILD_HOST:-github}"
export PATH="${CLANG_DIR}/bin:$PATH"

if [ "${USE_CCACHE:-false}" = "true" ] && command -v ccache &>/dev/null; then
  echo "[CCACHE] Compiler acceleration ENABLED"
  _CC="ccache clang"
  ccache -z 2>/dev/null || true
else
  echo "[CCACHE] Compiler acceleration DISABLED (clean pure clang build)"
  _CC="clang"
fi

MAKE_FLAGS=(
  -j$(nproc)
  O="${OUT_DIR}/dist"
  ARCH=arm64
  SUBARCH=arm64
  LLVM=1
  LLVM_IAS=1
  CC="$_CC"
  HOSTCC=clang
  HOSTCXX=clang++
  HOSTLD=ld.lld
  LD=ld.lld
  AR=llvm-ar
  NM=llvm-nm
  OBJCOPY=llvm-objcopy
  OBJDUMP=llvm-objdump
  STRIP=llvm-strip
  OBJSIZE=llvm-size
  READELF=llvm-readelf
  CROSS_COMPILE=aarch64-linux-gnu-
  CROSS_COMPILE_ARM32=arm-linux-gnueabi-
  KBUILD_BUILD_USER="$KBUILD_BUILD_USER"
  KBUILD_BUILD_HOST="$KBUILD_BUILD_HOST"
  KCFLAGS="-pipe -fno-strict-aliasing -fno-common -Wno-error -Wno-unknown-warning-option -Wno-array-bounds -Wno-stringop-overflow -Wno-mismatched-function-types -Wno-unused-variable -Wno-misleading-indentation -Wno-incompatible-function-pointer-types -mllvm -polly -mllvm -polly-ast-use-context -mllvm -polly-invariant-load-hoisting -mllvm -polly-run-inliner -mllvm -polly-vectorizer=stripmine -mllvm -polly-loopfusion-greedy=1 -mllvm -polly-reschedule=1 -mllvm -polly-postopts=1 -mllvm -polly-run-dce"
  LLVM_PARALLEL_LINK_JOBS=2
)
[[ "$SOURCE_TYPE" == "oss" ]] && MAKE_FLAGS+=(BRANCH=android13-5.15-lts KMI_GENERATION=8)
MAKE_FLAGS+=(LOCALVERSION="")

set -o pipefail
mkdir -p "${OUT_DIR}/dist"
cd "$KERNEL_SRC"

LOG="/tmp/build_${SOURCE_TYPE}.log"

# Guard the generated version code at its source: Kbuild regenerates this
# header on every make invocation, so editing the output after prepare is lost.
python3 - Makefile <<'PY'
from pathlib import Path
import sys

makefile = Path(sys.argv[1])
lines = makefile.read_text().splitlines(keepends=True)
start = [i for i, line in enumerate(lines) if line == "define filechk_version.h\n"]
if len(start) != 1:
    raise SystemExit(f"Expected one filechk_version.h rule in {makefile}")
i = start[0]
rule = ''.join(lines[i:i + 16])
if "echo '#ifndef LINUX_VERSION_CODE'" in rule:
    if (rule.count("echo '#ifndef LINUX_VERSION_CODE'") != 1 or
            rule.count("echo '#endif'") != 1):
        raise SystemExit(f"Incomplete version-code guard in {makefile}")
    sys.exit(0)
if not lines[i + 1].lstrip().startswith("if [ $(SUBLEVEL) -gt 255 ]"):
    raise SystemExit(f"Unexpected filechk_version.h rule in {makefile}")
end = next((j for j in range(i + 1, min(i + 20, len(lines)))
            if lines[j].lstrip().startswith("echo '#define KERNEL_VERSION")), None)
if end is None or not lines[end - 1].lstrip().startswith("fi;"):
    raise SystemExit(f"Could not locate version-code generator boundaries in {makefile}")
lines.insert(i + 1, "\techo '#ifndef LINUX_VERSION_CODE'; \\\n")
end += 1
lines.insert(end, "\techo '#endif'; \\\n")
makefile.write_text(''.join(lines))
PY

echo "[${SOURCE_TYPE^^}] Building defconfig: $DEFCONFIG"
make "${MAKE_FLAGS[@]}" "$DEFCONFIG"

# clone-source.sh records KERNEL_SHA before build-time commits move HEAD.
KERNEL_SHA="${KERNEL_SHA:-$(git -C "$KERNEL_SRC" rev-parse --short=7 HEAD 2>/dev/null || echo "unknown")}"
# Match the android-release prefix to the real source version (6.12 branch
# keeps the spoofed 6.12.25 Makefile, 5.15 branch reports a true 5.15.x).
_kmaj=$(awk '/^VERSION =/{print $3}' "$KERNEL_SRC/Makefile")
_min=$(awk '/^PATCHLEVEL =/{print $3}' "$KERNEL_SRC/Makefile")
case "${_kmaj}.${_min}" in
  6.12) _rel=android16-6 ;;
  5.15) _rel=android13-5 ;;
  *)    _rel="${_kmaj}.${_min}" ;;
esac
./scripts/config --file "${OUT_DIR}/dist/.config" \
  --set-str LOCALVERSION "-${_rel}-r${GITHUB_RUN_NUMBER:-0}-b${GITHUB_SHA:0:7}-k${KERNEL_SHA}"
make "${MAKE_FLAGS[@]}" olddefconfig
make "${MAKE_FLAGS[@]}" prepare

echo "[${SOURCE_TYPE^^}] Building Image + modules..."
if ! make "${MAKE_FLAGS[@]}" Image modules 2>&1 | tee "$LOG"; then
  echo "[FAIL] ${SOURCE_TYPE^^} build failed:"
  tail -100 "$LOG"
  exit 1
fi

if [ -f "${OUT_DIR}/dist/arch/arm64/boot/Image" ]; then
  cp "${OUT_DIR}/dist/arch/arm64/boot/Image" "${OUT_DIR}/dist/Image"
  echo "[${SOURCE_TYPE^^}] Image copied to ${OUT_DIR}/dist/Image"
else
  echo "[FAIL] Image file not found in build directory!"
  exit 1
fi

echo "[${SOURCE_TYPE^^}] Installing modules..."
MODULES_OUT="${OUT_DIR}/modules-${SOURCE_TYPE}"
rm -rf "$MODULES_OUT"
mkdir -p "$MODULES_OUT"
make "${MAKE_FLAGS[@]}" INSTALL_MOD_PATH="$MODULES_OUT" INSTALL_MOD_STRIP=1 modules_install

# seiran-caf: collect the full vendor module set for marble-style packaging
KERNEL_BRANCH=$(git -C "$KERNEL_SRC" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
if [ "$KERNEL_BRANCH" = "5.15-caf" ]; then
  echo "[CAF] Collecting ALL modules for vendor_dlkm packaging..."
  CAF_OUT="${OUT_DIR}/dist/ko-caf"
  rm -rf "$CAF_OUT"; mkdir -p "$CAF_OUT"
  find "$MODULES_OUT" -name '*.ko' | while read -r ko; do
    cp "$ko" "$CAF_OUT/"
  done
  echo "[CAF] Collected $(ls "$CAF_OUT" | wc -l) modules"
fi

echo "[${SOURCE_TYPE^^}] Collecting zram.ko / zsmalloc.ko..."
KO_OUT="${OUT_DIR}/dist/ko"
mkdir -p "$KO_OUT"
ZRAM_KO=$(find "$MODULES_OUT" -name 'zram.ko' | head -1)
ZSMALLOC_KO=$(find "$MODULES_OUT" -name 'zsmalloc.ko' | head -1)
if [ -n "$ZRAM_KO" ]; then
  cp "$ZRAM_KO" "$KO_OUT/zram.ko"
else
  echo "[WARN] zram.ko not found after modules_install — module packaging will be skipped for ${SOURCE_TYPE}"
fi
if [ -n "$ZSMALLOC_KO" ]; then
  cp "$ZSMALLOC_KO" "$KO_OUT/zsmalloc.ko"
else
  echo "[WARN] zsmalloc.ko not found after modules_install — module packaging will be skipped for ${SOURCE_TYPE}"
fi
ENCORE_FAS_KO=$(find "$MODULES_OUT" -name 'encore_fas.ko' | head -1)
ATH9K_HTC_KO=$(find "$MODULES_OUT" -name 'ath9k_htc.ko' | head -1)
MAC80211_KO=$(find "$MODULES_OUT" -name 'mac80211.ko' | head -1)
CFG80211_KO=$(find "$MODULES_OUT" -name 'cfg80211.ko' | head -1)
if [ -n "$ENCORE_FAS_KO" ]; then
  cp "$ENCORE_FAS_KO" "$KO_OUT/encore_fas.ko"
  echo "[${SOURCE_TYPE^^}] Collecting encore_fas.ko..."
fi
if [ -n "$ATH9K_HTC_KO" ]; then
  cp "$ATH9K_HTC_KO" "$KO_OUT/ath9k_htc.ko"
  echo "[${SOURCE_TYPE^^}] Collecting ath9k_htc.ko..."
fi
if [ -n "$MAC80211_KO" ]; then
  cp "$MAC80211_KO" "$KO_OUT/mac80211.ko"
  echo "[${SOURCE_TYPE^^}] Collecting mac80211.ko..."
fi
if [ -n "$CFG80211_KO" ]; then
  cp "$CFG80211_KO" "$KO_OUT/cfg80211.ko"
  echo "[${SOURCE_TYPE^^}] Collecting cfg80211.ko..."
fi
BR_NETFILTER_KO=$(find "$MODULES_OUT" -name 'br_netfilter.ko' | head -1)
if [ -n "$BR_NETFILTER_KO" ]; then
  cp "$BR_NETFILTER_KO" "$KO_OUT/br_netfilter.ko"
  echo "[${SOURCE_TYPE^^}] Collecting br_netfilter.ko..."
fi
ATH_KO=$(find "$MODULES_OUT" -name 'ath.ko' | head -1)
ATH9K_HW_KO=$(find "$MODULES_OUT" -name 'ath9k_hw.ko' | head -1)
ATH9K_COMMON_KO=$(find "$MODULES_OUT" -name 'ath9k_common.ko' | head -1)
if [ -n "$ATH_KO" ]; then
  cp "$ATH_KO" "$KO_OUT/ath.ko"
  echo "[${SOURCE_TYPE^^}] Collecting ath.ko..."
fi
if [ -n "$ATH9K_HW_KO" ]; then
  cp "$ATH9K_HW_KO" "$KO_OUT/ath9k_hw.ko"
  echo "[${SOURCE_TYPE^^}] Collecting ath9k_hw.ko..."
fi
if [ -n "$ATH9K_COMMON_KO" ]; then
  cp "$ATH9K_COMMON_KO" "$KO_OUT/ath9k_common.ko"
  echo "[${SOURCE_TYPE^^}] Collecting ath9k_common.ko..."
fi
RTL8188GU_KO=$(find "$MODULES_OUT" -name '8188gu.ko' | head -1)
if [ -n "$RTL8188GU_KO" ]; then
  cp "$RTL8188GU_KO" "$KO_OUT/8188gu.ko"
  echo "[${SOURCE_TYPE^^}] Collecting 8188gu.ko..."
fi

DURATION=$(( $(date +%s) - START ))
if [ "${USE_CCACHE:-false}" = "true" ] && command -v ccache &>/dev/null; then
  echo "[CCACHE] Statistics:"
  ccache -s 2>/dev/null || true
fi
echo "✅ Build done in $((DURATION/60))m $((DURATION%60))s"
echo "duration=$DURATION" >> "${GITHUB_OUTPUT:-/dev/null}"

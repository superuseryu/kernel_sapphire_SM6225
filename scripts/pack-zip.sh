#!/usr/bin/env bash
# pack-zip.sh — pack AnyKernel3 zip per variant
# env: SOURCE_TYPE, KSU_TYPE, BUILD_TYPE, WORK_DIR
set -e

: "${SOURCE_TYPE:?}"
: "${KSU_TYPE:?}"
: "${WORK_DIR:?}"
: "${BUILD_TYPE:-stable}"

AK3_REPO="https://github.com/superuseryu/AnyKernel3"
IMAGE="${WORK_DIR}/out/dist/Image"

[ -f "$IMAGE" ] || { echo "[ERROR] Image not found: $IMAGE"; exit 1; }

# Read kernel sublevel from build output — extract X.Y.Z only, drop uname suffix
VERSION_FILE="${WORK_DIR}/out/dist/kernel_version.txt"
_raw=$([ -f "$VERSION_FILE" ] && tr -d '[:space:]' < "$VERSION_FILE" || echo "5.15.x")
KERNEL_VERSION=$(echo "$_raw" | grep -oP '^\d+\.\d+\.\d+' || echo "$_raw")

# Derive labels from env
SRC_LABEL="${SOURCE_TYPE^^}"

case "${KSU_TYPE}" in
  ksun) KSU_LABEL="KSU-Next" ;;
  sksu) KSU_LABEL="SukiSU-Ultra" ;;
  none) KSU_LABEL="NoKSU"   ;;
  *)    KSU_LABEL="${KSU_TYPE}" ;;
esac

[ "$BUILD_TYPE" = "testing" ] && SUFFIX="-testing" || SUFFIX=""
ZIP_NAME="AK3-${SRC_LABEL}-${KSU_LABEL}-${KERNEL_VERSION}-$(date +'%Y-%m')${SUFFIX}.zip"

# Named image used by AIO pack-release.sh when extracting
case "$KSU_TYPE" in
  ksun) IMAGE_NAME="Image.oss.ksu"  ;;
  sksu) IMAGE_NAME="Image.oss.sksu" ;;
  none) IMAGE_NAME="Image.oss.noksu";;
  *)    IMAGE_NAME="Image"          ;;
esac

cd "$WORK_DIR"
# caf branch uses the Sapphire-Caf AK3 branch (marble-style vendor_dlkm flow)
KERNEL_BRANCH=$(git -C "${KERNEL_SRC:-$WORK_DIR/kernel_src}" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
AK3_BRANCH="master"
if [ "$KERNEL_BRANCH" = "5.15-caf" ]; then
  AK3_BRANCH="Sapphire-Caf"
fi
git clone --depth=1 --branch "$AK3_BRANCH" "$AK3_REPO" ak3_tmp
[ -d "${GITHUB_WORKSPACE}/anykernel/ramdisk" ] && cp -r "${GITHUB_WORKSPACE}/anykernel/ramdisk/." "ak3_tmp/ramdisk/"

# Per-variant ZIP: only Image (for flashing) — no named copy to keep size lean
cp "$IMAGE" "ak3_tmp/Image"

# Bundle zram modules if available (globally, all variants)
KO_DIR="${WORK_DIR}/out/dist/ko"
if [ "$KERNEL_BRANCH" = "5.15-caf" ] && [ -d "${WORK_DIR}/out/dist/ko-caf" ]; then
  echo "[INFO] CAF packaging: filling _vendor_dlkm_modules..."
  mkdir -p "ak3_tmp/_vendor_dlkm_modules"
  cp "${WORK_DIR}/out/dist/ko-caf"/*.ko "ak3_tmp/_vendor_dlkm_modules/"
  # Keep ROM's zram/zsmalloc OUT of vendor_dlkm (system_dlkm owns them;
  # blocking them here avoids version clash with the stock 5.15.123 pair)
  rm -f "ak3_tmp/_vendor_dlkm_modules/zram.ko" "ak3_tmp/_vendor_dlkm_modules/zsmalloc.ko"
  # Regenerate modules.dep against the real on-device path (CI-side depmod)
  VDD="ak3_tmp/_vendor_dlkm_modules"
  TMPD=$(mktemp -d)
  mkdir -p "$TMPD/lib/modules/1.1"
  cp $VDD/*.ko "$TMPD/lib/modules/1.1/"
  depmod -b "$TMPD" 1.1
  cp "$TMPD/lib/modules/1.1/modules.alias" "$VDD/modules.alias"
  cp "$TMPD/lib/modules/1.1/modules.softdep" "$VDD/modules.softdep"
  sed -e "s| | /vendor/lib/modules/|g" -e "s|^|/vendor/lib/modules/|g" "$TMPD/lib/modules/1.1/modules.dep" > "$VDD/modules.dep"
  cp "$TMPD/lib/modules/1.1/modules.dep" "$VDD/modules.dep.plain"
  rm -rf "$TMPD"
  echo "[INFO] CAF: $(ls $VDD/*.ko | wc -l) modules packaged with regenerated modules.dep"
  # Carry the ROM's module metadata (load order, blocklist, options) so the
  # stock modprobe flow keeps its exact ordering with our rebuilt modules.
  ROM_MODULES="/vendor_dlkm/lib/modules"
  for f in modules.load modules.load.recovery modules.blocklist modules.options system_dlkm.modules.blocklist; do
    [ -f "$ROM_MODULES/$f" ] && cp "$ROM_MODULES/$f" "$VDD/$f"
  done
fi
KO_DIR="${WORK_DIR}/out/dist/ko"
if [ -f "${KO_DIR}/zram.ko" ] && [ -f "${KO_DIR}/zsmalloc.ko" ]; then
  mkdir -p "ak3_tmp/modules/system/lib/modules"
  cp "${KO_DIR}/zram.ko"     "ak3_tmp/modules/system/lib/modules/"
  cp "${KO_DIR}/zsmalloc.ko" "ak3_tmp/modules/system/lib/modules/"
  [ -f "${KO_DIR}/encore_fas.ko" ] && cp "${KO_DIR}/encore_fas.ko" "ak3_tmp/modules/system/lib/modules/" && echo "[INFO] encore_fas.ko bundled"
  echo "[INFO] zram modules bundled into zip"
else
  echo "[WARN] zram.ko/zsmalloc.ko not found in ${KO_DIR} — skipping module bundle"
fi

cd ak3_tmp
bash "${GITHUB_WORKSPACE}/scripts/signing/ci-sign.sh" "$PWD"
zip -r9 "../${ZIP_NAME}" * -x .git/*
cd ..
rm -rf ak3_tmp

SIZE_MB=$(echo "scale=2; $(stat -c%s "$ZIP_NAME") / 1024 / 1024" | bc | sed 's/^\./0./')
echo "✅ Packed: $ZIP_NAME ($SIZE_MB MB)"

echo "ZIP_NAME=$ZIP_NAME"         >> "${GITHUB_ENV:-/dev/null}"
echo "ZIP_SIZE_MB=$SIZE_MB"       >> "${GITHUB_ENV:-/dev/null}"
echo "DATE_TAG=$BUILD_DATE"       >> "${GITHUB_ENV:-/dev/null}"
echo "IMAGE_NAME=$IMAGE_NAME"     >> "${GITHUB_ENV:-/dev/null}"

#!/usr/bin/env bash
# clone-source.sh -- clone OSS kernel source
# env: SOURCE_TYPE, KERNEL_SRC (output dir)
set -e

: "${SOURCE_TYPE:?}"
: "${KERNEL_SRC:=$WORK_DIR/kernel_src}"

mkdir -p "$KERNEL_SRC"

case "$SOURCE_TYPE" in
  oss)
    SEIRAN_REPO="${SEIRAN_REPO:-https://github.com/superuseryu/kernel_xiaomi_sm6225}"
    SEIRAN_BRANCH="${SEIRAN_BRANCH:-6.12}"
    echo "[OSS] Cloning $SEIRAN_REPO@$SEIRAN_BRANCH ..."
    for attempt in 1 2 3; do
      git clone --recursive --branch "$SEIRAN_BRANCH" "$SEIRAN_REPO" "$KERNEL_SRC" --depth=1 && break
      echo "[WARN] Attempt $attempt failed, retrying in 30s..."
      rm -rf "$KERNEL_SRC" && mkdir -p "$KERNEL_SRC"
      sleep 30
    done
    [ -d "$KERNEL_SRC/.git" ] || { echo "[ERROR] OSS clone failed after 3 attempts"; exit 1; }
    # Record the branch tip before build-time commits shift HEAD, so the
    # -k<sha> in uname -r names the kernel repo commit, not the runner patch.
    KERNEL_SHA=$(git -C "$KERNEL_SRC" rev-parse --short=7 HEAD 2>/dev/null || echo "unknown")
    echo "KERNEL_SHA=$KERNEL_SHA" >> "${GITHUB_ENV:-/dev/null}"
    echo "[OSS] Kernel SHA: $KERNEL_SHA"
    ;;

  *)
    echo "[ERROR] Unknown SOURCE_TYPE: $SOURCE_TYPE (valid: oss)"
    exit 1
    ;;
esac

echo "[OK] Source cloned: $KERNEL_SRC"
echo "KERNEL_SRC=$KERNEL_SRC" >> "${GITHUB_ENV:-/dev/null}"

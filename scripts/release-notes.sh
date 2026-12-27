#!/usr/bin/env bash
# release-notes.sh — generate release body
set -e

: "${BUILD_TYPE:-stable}"
: "${WORKFLOW_TYPE:-aio}"
: "${RUN_URL:?}"
: "${REPO:?}"
: "${SHA:?}"

SHORT_SHA="${SHA:0:9}"
COMMIT_URL="https://github.com/${REPO}/commit/${SHA}"
BODY=""

# Legacy restriction banner
if [ "$WORKFLOW_TYPE" = "legacy" ]; then
  BODY="${BODY}> [!NOTE]"$'\n'
  BODY="${BODY}> GKI-Legacy targets the 5.15.123 ABI (AOSP 2023-10) for Android 13/14 ROMs. On Android 15+, use main [Seiran-GKI](https://github.com/${REPO}/releases/latest) instead."$'\n\n'
fi

# Compat restriction banner
if [ "$WORKFLOW_TYPE" = "compat" ]; then
  BODY="${BODY}> [!NOTE]"$'\n'
  BODY="${BODY}> GKI-Compat targets an older GKI ABI and works across Android 13–17. Use it if your ROM is on **Android 13 or 14**. On Android 15+, use main [Seiran-GKI](https://github.com/${REPO}/releases/latest) instead."$'\n\n'
fi

# Testing warning banner
if [ "$BUILD_TYPE" = "testing" ]; then
  BODY="${BODY}> [!WARNING]"$'\n'
  BODY="${BODY}> Testing build — debug stripped, perf/sched configs non-default. Expect rough edges."$'\n\n'
fi

BODY="${BODY}**KSU-Next Manager:** [${KSUN_TAG:-Dev Build}](${KSUN_MANAGER_URL})"$'\n'
BODY="${BODY}**SukiSU-Ultra Manager:** [${SKSU_TAG:-CI}](${SKSU_MANAGER_URL})"$'\n'
BODY="${BODY}**SUSFS module:** [${SUSFS_VERSION}](${SUSFS_MODULE_URL})"$'\n'
BODY="${BODY}**Kernel base:** \`${KERNEL_VERSION:-6.12-android16}\`"$'\n'

if [ "${USE_CCACHE:-false}" = "true" ]; then
  BODY="${BODY}**Compiler:** Neutron Clang (Ccache Accelerated)"$'\n\n'
else
  BODY="${BODY}**Compiler:** Neutron Clang (Clean Build)"$'\n\n'
fi


if [ "$WORKFLOW_TYPE" = "compat" ]; then
  BODY="${BODY}**Variants:** GKI-Compat (KSU-Next · SukiSU-Ultra · NoKSU)"$'\n'
  BODY="${BODY}**Supported:** Android 13+ (recommended if your ROM is A13/A14)"$'\n'
elif [ "$WORKFLOW_TYPE" = "legacy" ]; then
  BODY="${BODY}**Variants:** GKI-Legacy (KSU-Next · BakaSU · NoKSU)"$'\n'
  BODY="${BODY}**Supported:** Android 13 / 14 only (5.15.123 ABI)"$'\n'
else
  BODY="${BODY}**Variants:** GKI (KSU-Next · SukiSU-Ultra · NoKSU)"$'\n'
  BODY="${BODY}**Supported:** Android 15+"$'\n'
fi
BODY="${BODY}**ROM:** AOSP-based recommended — stock MIUI/HyperOS may have issues"$'\n'
BODY="${BODY}**Issues:** [t.me/home_yu_chat](https://t.me/home_yu_chat) · Critical → PM directly"$'\n\n'

# Manager version warning — all builds
BODY="${BODY}> [!IMPORTANT]"$'\n'
BODY="${BODY}> **Manager version must match kernel version.** Can't grant root / manager shows errors? Use the manager links above — not stable releases. Mismatch = can't grant root."$'\n\n'


BODY="${BODY}**Commit:** [\`${SHORT_SHA}\`](${COMMIT_URL})"$'\n'
BODY="${BODY}**Per-build details:** [Run #${GITHUB_RUN_NUMBER} summary](${RUN_URL})"$'\n'
BODY="${BODY}> Full build logs in \`build-audit-logs-*.zip\` below."

{
  echo "RELEASE_BODY<<EOREL"
  echo "$BODY"
  echo "EOREL"
} >> "${GITHUB_ENV:-/dev/null}"

echo "[OK] Release body generated"

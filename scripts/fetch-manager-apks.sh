#!/usr/bin/env bash
# fetch-manager-apks.sh — pull manager APK from upstream CI artifact, attach to release
# env: GITHUB_TOKEN, KSUN_MANAGER_ARTIFACT_ID, KSUN_MANAGER_SPOOFED_ARTIFACT_ID, SKSU_MANAGER_ARTIFACT_ID
set -e

mkdir -p ./manager_apks

_fetch() {
  local repo="$1" artifact_id="$2" label="$3"
  if [ -z "$artifact_id" ]; then
    echo "[SKIP] No artifact ID for $label"
    return 0
  fi

  local tmp="/tmp/mgr_${label}"
  mkdir -p "$tmp"

  local attempt ok=0
  for attempt in 1 2 3; do
    if curl -sfL --max-time 60 --location \
      -H "Authorization: Bearer ${GITHUB_TOKEN}" \
      -H "Accept: application/vnd.github+json" \
      "https://api.github.com/repos/${repo}/actions/artifacts/${artifact_id}/zip" \
      -o "${tmp}/artifact.zip"; then
      ok=1
      break
    fi
    echo "[WARN] Fetch attempt ${attempt}/3 failed for $label — retrying in 5s"
    sleep 5
  done
  if [ "$ok" -ne 1 ]; then
    echo "[WARN] Fetch failed for $label after 3 attempts — skipping"
    return 0
  fi

  unzip -j "${tmp}/artifact.zip" "*.apk" -d "${tmp}/" 2>/dev/null \
    || { echo "[WARN] No APK in $label artifact — skipping"; return 0; }

  local apk
  # Prefer arm64-v8a; fall back to universal; last resort: whatever find gives first.
  apk=$(find "${tmp}" -name "*arm64-v8a*.apk" | head -1)
  [ -z "$apk" ] && apk=$(find "${tmp}" -name "*universal*.apk" | head -1)
  [ -z "$apk" ] && apk=$(find "${tmp}" -name "*.apk" | head -1)
  [ -z "$apk" ] && { echo "[WARN] APK not found post-extract for $label"; return 0; }

  local apk_name
  apk_name=$(basename "$apk")

  # Keep upstream's own Gradle-generated filename (e.g.
  # KernelSU_Next_v3.3.0_33214-release.apk) instead of inventing ours.
  local dest="./manager_apks/${apk_name}"
  if [ -e "$dest" ]; then
    echo "[WARN] Filename collision for $label: $(basename "$apk") already fetched — skipping to avoid overwrite."
    return 0
  fi

  cp "$apk" "$dest"
  echo "[OK] $(basename "$apk") ($(du -h "$dest" | cut -f1))"
}

# _fetch_release <repo> <asset_glob> <label> — download a manager APK from a
# GitHub release when no CI artifact ID is available.
_fetch_release() {
  local repo="$1" glob="$2" label="$3"
  local url json asset dl tmp apk apk_name dest

  # GITHUB_TOKEN is set in CI; anonymous api.github.com is rate-limited per
  # runner IP, which made curl -sf fail silently and skip the fallback.
  local auth=()
  [ -n "${GITHUB_TOKEN:-}" ] && auth=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
  json=$(curl -sf --max-time 20 "${auth[@]}" \
    "https://api.github.com/repos/${repo}/releases/latest") || {
    echo "[FALLBACK] $label: no GitHub release reachable for $repo"
    return 0
  }
  # Prefer arm64-v8a, then universal, then any APK.
  for pat in '.*arm64-v8a.*\.apk$' '.*universal.*\.apk$' '.*\.apk$'; do
    asset=$(jq -r --arg pat "$pat" \
      '.assets[].name | select(. != null) | select(test($pat))' \
      <<< "$json" 2>/dev/null | head -1)
    [ -n "$asset" ] && break
  done
  [ -n "$asset" ] || { echo "[FALLBACK] $label: no APK asset in $repo latest release"; return 0; }

  url=$(jq -r --arg asset "$asset" \
    '.assets[] | select(.name == $asset) | .browser_download_url' <<< "$json")
  [ -n "$url" ] || { echo "[FALLBACK] $label: no download URL for $asset"; return 0; }

  tmp="/tmp/mgr_${label}_rel"
  mkdir -p "$tmp"
  curl -sfL --max-time 120 --location "$url" -o "${tmp}/${asset}" || {
    echo "[FALLBACK] $label: download failed for $asset"
    return 0
  }

  apk=$(find "$tmp" -name "*arm64-v8a*.apk" | head -1)
  [ -z "$apk" ] && apk=$(find "$tmp" -name "*universal*.apk" | head -1)
  [ -z "$apk" ] && apk=$(find "$tmp" -name "*.apk" | head -1)
  [ -z "$apk" ] && { echo "[FALLBACK] $label: downloaded asset is not an APK"; return 0; }

  apk_name=$(basename "$apk")
  dest="./manager_apks/${apk_name}"
  if [ -e "$dest" ]; then
    echo "[FALLBACK] $label: $apk_name already present — skipping"
    return 0
  fi
  cp "$apk" "$dest"
  echo "[FALLBACK] $label: attached release APK $apk_name ($(du -h "$dest" | cut -f1))"
}

_fetch "KernelSU-Next/KernelSU-Next" "${KSUN_MANAGER_ARTIFACT_ID:-}"         "ksun"
_fetch "KernelSU-Next/KernelSU-Next" "${KSUN_MANAGER_SPOOFED_ARTIFACT_ID:-}" "ksun-spoofed"
_fetch "SukiSU-Ultra/SukiSU-Ultra" "${SKSU_MANAGER_ARTIFACT_ID:-}"           "sksu"
_fetch "SukiSU-Ultra/SukiSU-Ultra" "${SKSU_MANAGER_SPOOFED_ARTIFACT_ID:-}"   "sksu-spoofed"

# SukiSU driver builds come from a Forgejo instance whose CI artifacts are not
# reachable via API, so fall back to the mirror's release APK when the lookup
# produced no artifact.
if [ -z "${SKSU_MANAGER_ARTIFACT_ID:-}" ] && ! ls ./manager_apks/ 2>/dev/null | grep -qi "sukisu"; then
  _fetch_release "SukiSU-Ultra/SukiSU-Ultra" "sksu-release"
fi

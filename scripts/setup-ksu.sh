#!/usr/bin/env bash
# setup-ksu.sh - integrate KSU variant + SUSFS into kernel source
# env: KSU_TYPE (ksun|sksu|none), KERNEL_DIR, WORK_DIR
# optional env:
#   SUKISU_REPO_URL - SukiSU repo URL (default: https://git.zako.shirkneko.top:20004/shirkneko/SukiSU)
#   SUKISU_BRANCH - SukiSU branch to clone (default: builtin)
#   SUKISU_REF - optional exact 40-character SukiSU commit SHA
#   KSUN_TAG_PIN, SKSU_TAG_PIN, SUSFS_COMMIT_PIN - if set, checkout
#   that exact ref instead of floating branch HEAD. Pins may be tags, branches,
#   or 40-character commit SHAs. SUKISU_* overrides take precedence for SukiSU.
#   Used only by check-updates.yml's verify gate to test a specific candidate
#   before it is committed to source-pins.json.
set -e

: "${KSU_TYPE:?}"
: "${KERNEL_DIR:?}"
: "${WORK_DIR:?}"

git config --global init.defaultBranch main
git config --global advice.addEmbeddedRepo false

cd "$KERNEL_DIR"

# Detect kernel-release-spoof: VERSION=6 PATCHLEVEL=12 in Makefile
_SPOOF_ACTIVE=0
if [ -f "Makefile" ]; then
  if grep -q '^VERSION = 6' Makefile && grep -q '^PATCHLEVEL = 12' Makefile; then
    _SPOOF_ACTIVE=1
  fi
else
  echo "[WARN] Makefile not found; treating as not spoofed"
fi

_link_ksu_driver() {
  local DIR="$1"   # KernelSU-Next or SukiSU-Ultra
  [ ! -L "drivers/kernelsu" ] && [ ! -d "drivers/kernelsu" ] && \
    ln -sf "../${DIR}" drivers/kernelsu
  grep -q "obj-.*kernelsu" drivers/Makefile || \
    echo 'obj-$(CONFIG_KSU) += kernelsu/' >> drivers/Makefile
  grep -q "kernelsu/Kconfig" drivers/Kconfig || \
    echo 'source "drivers/kernelsu/Kconfig"' >> drivers/Kconfig
}

_fix_susfs_fake_state() {
  # Replace fake_state with selinux_state (pershoot KSU-Next dropped fake_state)
  for f in security/selinux/hooks.c security/selinux/selinuxfs.c; do
    [ -f "$f" ] || continue
    python3 - "$f" <<'EOF'
import sys, subprocess
path = sys.argv[1]
src = open(path).read()
replacements = [
    ('#ifdef CONFIG_KSU_SUSFS\nextern struct selinux_state fake_state;\nextern bool ksu_selinux_hide_running __read_mostly;\n#endif // #ifdef CONFIG_KSU_SUSFS',
     '#ifdef CONFIG_KSU_SUSFS\nextern bool ksu_selinux_hide_running __read_mostly;\n#endif // #ifdef CONFIG_KSU_SUSFS'),
    ('int fake_error = security_context_to_sid(&fake_state, value, size, &tmp_sid, GFP_KERNEL);',
     'int fake_error = security_context_to_sid(&selinux_state, value, size, &tmp_sid, GFP_KERNEL);'),
    ('extern struct selinux_state fake_state;\n',
     ''),
    ('security_context_to_sid(&fake_state, buf, size, &sid, GFP_KERNEL)',
     'security_context_to_sid(&selinux_state, buf, size, &sid, GFP_KERNEL)'),
    ('security_sid_to_context(&fake_state, sid, &canon, &len)',
     'security_sid_to_context(&selinux_state, sid, &canon, &len)'),
    ('security_context_str_to_sid(&fake_state, scon, &ssid, GFP_KERNEL)',
     'security_context_str_to_sid(&selinux_state, scon, &ssid, GFP_KERNEL)'),
    ('security_context_str_to_sid(&fake_state, tcon, &tsid, GFP_KERNEL)',
     'security_context_str_to_sid(&selinux_state, tcon, &tsid, GFP_KERNEL)'),
    ('security_compute_av_user(&fake_state, ssid, tsid, tclass, &avd)',
     'security_compute_av_user(&selinux_state, ssid, tsid, tclass, &avd)'),
]
for old, new in replacements:
    if old in src:
        src = src.replace(old, new)
open(path, 'w').write(src)
result = subprocess.run(['grep', '-n', 'fake_state', path], capture_output=True, text=True)
if result.stdout:
    print(f'[FAIL] fake_state still in {path}')
else:
    print(f'[OK] fake_state -> selinux_state in {path}')
EOF
  done
}

_inject_susfs_init() {
  local KSU_C="$1"
  [ ! -f "$KSU_C" ] && return 0
  grep -q "susfs_init" "$KSU_C" && return 0

  # inject include
  if ! grep -q "#include <linux/susfs.h>" "$KSU_C"; then
    if grep -q '#include "ksu.h"' "$KSU_C"; then
      sed -i '/#include "ksu.h"/a #include <linux\/susfs.h>' "$KSU_C"
    else
      sed -i '1i#include <linux/susfs.h>' "$KSU_C"
    fi
  fi

  # inject susfs_init() — 3 fallback anchors
  if grep -q "ksu_feature_init();" "$KSU_C"; then
    awk '/ksu_feature_init\(\);/{print; printf "#ifdef CONFIG_KSU_SUSFS\n\tsusfs_init();\n#endif\n"; next}1' "$KSU_C" > "$KSU_C.tmp" && mv "$KSU_C.tmp" "$KSU_C"
  elif grep -q "ksu_supercalls_init();" "$KSU_C"; then
    awk '/ksu_supercalls_init\(\);/{printf "#ifdef CONFIG_KSU_SUSFS\n\tsusfs_init();\n#endif\n"; print; next}1' "$KSU_C" > "$KSU_C.tmp" && mv "$KSU_C.tmp" "$KSU_C"
  elif grep -q "ksu_core_init();" "$KSU_C"; then
    awk '/ksu_core_init\(\);/{print; printf "#ifdef CONFIG_KSU_SUSFS\n\tsusfs_init();\n#endif\n"; next}1' "$KSU_C" > "$KSU_C.tmp" && mv "$KSU_C.tmp" "$KSU_C"
  else
    echo "[ERROR] _inject_susfs_init: no anchor found in $KSU_C"; return 1
  fi

  if grep -q "susfs_init" "$KSU_C"; then
    echo "[OK] susfs_init injected into $KSU_C"
  else
    echo "[ERROR] susfs_init injection failed in $KSU_C"; return 1
  fi
}


# KernelSU-Next
_fix_susfs_log_rl_stubs() {
  # susfs4ksu 41da83f added SUSFS_LOGI_RL/LOGE_RL but defined them only when
  # CONFIG_KSU_SUSFS_ENABLE_LOG=y; the !ENABLE_LOG branch has no stubs.
  local F="fs/susfs.c"
  [ -f "$F" ] || return 0
  grep -qE '^#define SUSFS_LOGI_RL\(fmt, \.\.\.\)[[:space:]]*$' "$F" && return 0
  if [ "$(grep -cxF '#define SUSFS_LOGE(fmt, ...) ' "$F")" != 1 ]; then
    echo "[FAIL] _fix_susfs_log_rl_stubs: expected exactly 1 empty SUSFS_LOGE stub in $F"
    return 1
  fi
  sed -i '/^#define SUSFS_LOGE(fmt, \.\.\.) $/a #define SUSFS_LOGI_RL(fmt, ...) \n#define SUSFS_LOGE_RL(fmt, ...) ' "$F"
  echo "[OK] susfs.c: added SUSFS_LOG*_RL stubs"
}

_pin_susfs_lvc() {
  # kernel-release-spoof sets VERSION=6 PATCHLEVEL=12, so susfs took 6.x branches.
  # Pin LINUX_VERSION_CODE in fs/susfs.c and include/linux/susfs.h.
  local F="fs/susfs.c"
  if [ -f "$F" ] && ! grep -q "sapphire: pin LINUX_VERSION_CODE" "$F"; then
    if [ "$(grep -c '^#include "mount.h"$' "$F")" = 1 ]; then
      sed -i '/^#include "mount.h"$/a /* sapphire: pin LINUX_VERSION_CODE to real 5.15.220 (spoofed to 6.12) */\n#undef LINUX_VERSION_CODE\n#define LINUX_VERSION_CODE KERNEL_VERSION(5, 15, 220)' "$F"
      echo "[OK] susfs.c: LINUX_VERSION_CODE pinned to 5.15.220"
    fi
  fi
  local H="include/linux/susfs.h"
  if [ -f "$H" ] && ! grep -q "sapphire: pin LINUX_VERSION_CODE" "$H"; then
    if [ "$(grep -c '^#include <linux/version.h>$' "$H")" = 1 ]; then
      sed -i '/^#include <linux\/version\.h>$/a /* sapphire: pin LINUX_VERSION_CODE to real 5.15.220 (spoofed to 6.12) */\n#undef LINUX_VERSION_CODE\n#define LINUX_VERSION_CODE KERNEL_VERSION(5, 15, 220)' "$H"
      echo "[OK] susfs.h: LINUX_VERSION_CODE pinned to 5.15.220"
    fi
  fi
}

_patch_susfs_def_h() {
  # Latest susfs_def.h calls current_uid() without <linux/cred.h>.
  # Breaks compile mid-file — everything declared after call site is unseen.
  local DEF_H="include/linux/susfs_def.h"
  [ -f "$DEF_H" ] || return 0
  grep -q "linux/cred.h" "$DEF_H" && return 0
  sed -i '1i #include <linux/cred.h>' "$DEF_H"
  echo "[OK] susfs_def.h: added linux/cred.h"
}


_patch_namespace_gki_hunk1() {
  # susfs patch hunk#1 fails on GKI: trace/hooks/blk.h shifts context lines.
  # Manually applies the rejected include + extern decls + CL_COPY_MNT_NS define.
  # After the manual edit, drop any leftover .rej so the next run is clean.
  grep -q "susfs_def.h" fs/namespace.c && return 0
  python3 - <<'EOF'
txt = open("fs/namespace.c").read()
txt = txt.replace(
    "#include <linux/mnt_idmapping.h>",
    "#include <linux/mnt_idmapping.h>\n\n"
    "#ifdef CONFIG_KSU_SUSFS_SUS_MOUNT\n"
    "#include <linux/susfs_def.h>\n"
    "#endif",
    1
)
txt = txt.replace(
    '#include "internal.h"',
    '#include "internal.h"\n\n'
    "#ifdef CONFIG_KSU_SUSFS_SUS_MOUNT\n"
    "extern bool susfs_is_current_ksu_domain(void);\n"
    "extern struct static_key_true susfs_is_sdcard_android_data_not_decrypted;\n\n"
    "#define CL_COPY_MNT_NS BIT(25)\n\n"
    "#endif",
    1
)
open("fs/namespace.c", "w").write(txt)
print("[OK] namespace.c: hunk#1 applied manually")
EOF
  # Drop leftover reject file from manual hunk application
  [ -f fs/namespace.c.rej ] && rm -f fs/namespace.c.rej && echo "[OK] removed fs/namespace.c.rej"
}

_patch_stat_gki_hunk5() {
  # upstream d3375e5dde1f ("fs/stat.c: avoid harmless garbage value problem in
  # vfs_statx_path()", 5.15.227 / CVE backports) inserts `if (error) goto out_path;`
  # between vfs_getattr() and stat->mnt_id, breaking SUSFS fs/stat.c hunk #5 and
  # leaving ksu_handle_stat() unhooked (causing `sh -c su` -> not found / 127).
  # Match the call site (&dfd), not the extern declaration at the top of fs/stat.c.
  if grep -q "ksu_handle_stat(&dfd" fs/stat.c; then
    rm -f fs/stat.c.rej
    return 0
  fi
  python3 - <<'EOF'
import sys

src = open("fs/stat.c").read()
anchor1 = "\terror = user_path_at(dfd, filename, lookup_flags, &path);"
anchor2 = "\tstat->mnt_id = real_mount(path.mnt)->mnt_id;\n"

if src.count(anchor1) != 1:
    print(f"[FAIL] stat.c: expected 1 user_path_at anchor, found {src.count(anchor1)}", file=sys.stderr)
    sys.exit(1)
if src.count(anchor2) != 1:
    print(f"[FAIL] stat.c: expected 1 mnt_id anchor, found {src.count(anchor2)}", file=sys.stderr)
    sys.exit(1)

if "struct filename *fname = NULL;" not in src:
    decl_anchor = "\tint error;\n\n\tif (flags & ~(AT_SYMLINK_NOFOLLOW"
    if src.count(decl_anchor) != 1:
        print("[FAIL] stat.c: vfs_statx local decl anchor not found", file=sys.stderr)
        sys.exit(1)
    src = src.replace(
        decl_anchor,
        "\tint error;\n#ifdef CONFIG_KSU_SUSFS\n\tstruct filename *fname = NULL;\n#endif\n\n\tif (flags & ~(AT_SYMLINK_NOFOLLOW",
        1,
    )

repl1 = """#ifdef CONFIG_KSU_SUSFS
\tfname = getname_flags(filename, lookup_flags, NULL);

\tif (likely(susfs_is_current_proc_no_su()))
\t\tgoto orig_flow;

\tif (static_branch_likely(&ksu_su_compat_enabled)) {
\t\tif (unlikely(__ksu_is_allow_uid_for_current(current_uid().val)))
\t\t\tksu_handle_stat(&dfd, &fname, &flags);
\t}

orig_flow:
\terror = filename_lookup(dfd, fname, lookup_flags, &path, NULL);
\tputname(fname);
#else
\terror = user_path_at(dfd, filename, lookup_flags, &path);
#endif"""

repl2 = """#ifdef CONFIG_KSU_SUSFS_SUS_KSTAT
\tif (stat->result_mask & (STATX_SUS_KSTAT_FUSE | STATX_SUS_KSTAT)) {
\t\tstat->result_mask &= ~(STATX_SUS_KSTAT_FUSE | STATX_SUS_KSTAT);
\t\tgoto bypass_orig_flow;
\t}
#endif // #ifdef CONFIG_KSU_SUSFS_SUS_KSTAT
\tstat->mnt_id = real_mount(path.mnt)->mnt_id;
#ifdef CONFIG_KSU_SUSFS_SUS_KSTAT
bypass_orig_flow:
#endif // #ifdef CONFIG_KSU_SUSFS_SUS_KSTAT
"""

src = src.replace(anchor1, repl1, 1).replace(anchor2, repl2, 1)
open("fs/stat.c", "w").write(src)
print("[OK] stat.c: hunk#5 (ksu_handle_stat + STATX_SUS_KSTAT) applied manually")
EOF
  [ -f fs/stat.c.rej ] && rm -f fs/stat.c.rej && echo "[OK] removed fs/stat.c.rej"
}

_apply_susfs_patches() {
  local SUSFS_PATCH="susfs4ksu/kernel_patches/50_add_susfs_in_gki-android13-5.15.patch"
  [ -f "$SUSFS_PATCH" ] && patch -p1 --forward --batch --fuzz=3 < "$SUSFS_PATCH" || true
  _patch_namespace_gki_hunk1
  _patch_stat_gki_hunk5
  local _leftover_rejs
  _leftover_rejs=$(find fs block drivers kernel mm scripts security include -name '*.rej' 2>/dev/null || true)
  if [ -n "$_leftover_rejs" ]; then
    echo "[FAIL] Unhandled SUSFS patch rejects:"
    printf '%s\n' "$_leftover_rejs"
    return 1
  fi
  mkdir -p fs include/linux
  cp -f susfs4ksu/kernel_patches/fs/*            fs/
  cp -f susfs4ksu/kernel_patches/include/linux/* include/linux/
  _patch_susfs_def_h
}

_fix_ksu_umount_missing_set() {
    # official KernelSU main repo") dropped kernel_umount_feature_set()'s
  # definition but left the struct reference to it -- breaks compile.
  # Still unfixed on builtin HEAD as of 2026-09-04. Self-deactivates once
  # upstream restores the definition (grep guard below).
  local KU_C="$1"
  [ -f "$KU_C" ] || return 0
  grep -q "kernel_umount_feature_set" "$KU_C" || return 0
  grep -q "static int kernel_umount_feature_set" "$KU_C" && return 0
  python3 - "$KU_C" <<'EOF'
import sys
path = sys.argv[1]
txt = open(path).read()
marker = "static int kernel_umount_feature_get(u64 *value)"
idx = txt.find(marker)
if idx == -1:
    print("[WARN] kernel_umount.c: get_handler anchor not found, skipping umount fix")
    sys.exit(0)
end = txt.find("\n}\n", idx) + 3
insert = (
    "\nstatic int kernel_umount_feature_set(u64 value)\n"
    "{\n"
    "    bool enable = value != 0;\n"
    "    ksu_kernel_umount_enabled = enable;\n"
    "    pr_info(\"kernel_umount: set to %d\\n\", enable);\n"
    "    return 0;\n"
    "}\n"
)
txt = txt[:end] + insert + txt[end:]
open(path, "w").write(txt)
print("[OK] kernel_umount.c: restored missing kernel_umount_feature_set")
EOF
}

_fix_susfs_exec_sksu() {
  # ShirkNeko SUSFS patch injects ksu_handle_execveat / ksu_install_su_fd
  # (syscall_event_bridge.c) and never ships these symbols. Strip all
  # CONFIG_KSU_SUSFS blocks from exec.c except the susfs_def.h include.
  # Self-deactivates if exec.c no longer has the markers.
  local EXEC_C="fs/exec.c"
  [ -f "$EXEC_C" ] || return 0
  grep -q "ksu_install_su_fd\|ksu_handle_execveat" "$EXEC_C" || return 0
  python3 - <<PYEOF "$EXEC_C"
import sys, re
path = sys.argv[1]
txt = open(path).read()

txt = re.sub(
    r'#ifdef CONFIG_KSU_SUSFS\nextern struct static_key_true ksu_su_compat_enabled;.*?#endif\n\n',
    '', txt, count=1, flags=re.DOTALL)
txt = re.sub(
    r'#ifdef CONFIG_KSU_SUSFS\n\s*bool is_su_session = false;\n#endif[^\n]*\n',
    '', txt, count=1, flags=re.DOTALL)
txt = re.sub(
    r'#ifdef CONFIG_KSU_SUSFS\n\s*if [(]likely[(]susfs_is_current_proc_no_su.*?#endif\n',
    '', txt, count=1, flags=re.DOTALL)
txt = re.sub(
    r'#ifdef CONFIG_KSU_SUSFS\n\s*if [(]unlikely[(]is_su_session.*?#endif[^\n]*\n',
    '', txt, count=1, flags=re.DOTALL)

open(path, 'w').write(txt)
print("[OK] exec.c: stripped exec.c SUSFS hooks")
PYEOF
}

# Return success for a full 40-character hexadecimal commit SHA.
_is_sha() {
  [[ "$1" =~ ^[0-9a-fA-F]{40}$ ]]
}

# Checkout an exact tag/ref in the given dir if a pin override was supplied.
# Hard-fails (not falls back) - this path is only used by the verify gate,
# so a bad pin should surface loudly rather than silently building HEAD.
_checkout_pin() {
  local DIR="$1" PIN="$2" LABEL="$3"
  [ -z "$PIN" ] && return 0
  echo "[PIN] ${LABEL}: checking out ${PIN} (override)"
  if _is_sha "$PIN"; then
    git -C "$DIR" fetch --depth=1 origin "$PIN" 2>/dev/null || true
  fi
  git -C "$DIR" checkout -q "$PIN" || {
    echo "[ERROR] ${LABEL}: failed to checkout pinned ref '${PIN}'"; exit 1;
  }
}

# Clone the SUSFS branch used by the build, optionally at an exact commit.
_clone_susfs() {
  git clone --depth=1 -b gki-android13-5.15 \
    https://gitlab.com/simonpunk/susfs4ksu.git susfs4ksu
  if _is_sha "${SUSFS_COMMIT_PIN:-}"; then
    _checkout_pin "susfs4ksu" "$SUSFS_COMMIT_PIN" "SUSFS"
  fi
  SUSFS_COMMIT=$(git -C susfs4ksu rev-parse HEAD 2>/dev/null || echo "unknown")
  echo "SUSFS_COMMIT=$SUSFS_COMMIT" >> "${GITHUB_ENV:-/dev/null}"
  echo "$SUSFS_COMMIT" > "$WORK_DIR/susfs_commit.txt"
  echo "[OK] SUSFS commit: $SUSFS_COMMIT"
}

_pin_lvc_after() {
  local F="$1" ANCHOR="$2" MODE="${3:-one}"
  [ -f "$F" ] || { echo "[FAIL] _pin_lvc_after: $F not found"; return 1; }
  local COUNT
  COUNT=$(grep -cFx -- "$ANCHOR" "$F")
  if [ "$MODE" = "all" ]; then
    [ "$COUNT" -ge 1 ] || { echo "[FAIL] _pin_lvc_after: expected >= 1 '$ANCHOR' in $F"; return 1; }
    grep -q "sapphire: pin LINUX_VERSION_CODE" "$F" && return 0
  else
    [ "$COUNT" = 1 ] || { echo "[FAIL] _pin_lvc_after: expected exactly 1 '$ANCHOR' in $F"; return 1; }
    # skip if pin already exists immediately after this specific anchor
    if grep -A1 -Fx -- "$ANCHOR" "$F" | grep -q "sapphire: pin LINUX_VERSION_CODE"; then
      return 0
    fi
  fi
  awk -v a="$ANCHOR" '{ print } $0 == a { print "/* sapphire: pin LINUX_VERSION_CODE to real 5.15.220 (spoofed to 6.12) */"; print "#undef LINUX_VERSION_CODE"; print "#define LINUX_VERSION_CODE KERNEL_VERSION(5, 15, 220)" }' "$F" > "$F.sapphire.tmp" \
    && cat "$F.sapphire.tmp" > "$F" && rm -f "$F.sapphire.tmp"
  echo "[OK] $F: LINUX_VERSION_CODE pinned to 5.15.220"
}

_pin_lvc_before() {
  local F="$1" ANCHOR="$2"
  [ -f "$F" ] || { echo "[FAIL] _pin_lvc_before: $F not found"; return 1; }
  if [ "$(grep -cF -- "$ANCHOR" "$F")" != 1 ]; then
    echo "[FAIL] _pin_lvc_before: expected exactly 1 '$ANCHOR' in $F"
    return 1
  fi
  # skip if pin already exists immediately before this specific anchor
  if grep -B1 -F -- "$ANCHOR" "$F" | grep -q "sapphire: pin LINUX_VERSION_CODE"; then
    return 0
  fi
  awk -v a="$ANCHOR" '{ if ($0 == a) { print "/* sapphire: pin LINUX_VERSION_CODE to real 5.15.220 (spoofed to 6.12) */"; print "#undef LINUX_VERSION_CODE"; print "#define LINUX_VERSION_CODE KERNEL_VERSION(5, 15, 220)" } print }' "$F" > "$F.sapphire.tmp" \
    && cat "$F.sapphire.tmp" > "$F" && rm -f "$F.sapphire.tmp"
  echo "[OK] $F: LINUX_VERSION_CODE pinned before '$ANCHOR'"
}

_pin_sksu_lvc() {
  # SukiSU-Ultra/builtin unity build: keep all LINUX_VERSION_CODE checks on 5.15
  # when kernel-release-spoof sets VERSION=6 PATCHLEVEL=12.
  if [ -f "SukiSU-Ultra/kernel/include/prelude.h" ]; then
    _pin_lvc_after "SukiSU-Ultra/kernel/include/prelude.h" '#include <linux/version.h>' all || return 1
    _pin_lvc_after "SukiSU-Ultra/kernel/include/arch.h" '#include <linux/version.h>' || return 1
    _pin_lvc_after "SukiSU-Ultra/kernel/hook/arm64/tiny_trampoline.h" '#include <linux/version.h>' || return 1
    _pin_lvc_after "SukiSU-Ultra/kernel/hook/arm64/branch_patch.h" '#include <linux/version.h>' || return 1
    _pin_lvc_after "SukiSU-Ultra/kernel/feature/mount_hide.c" '#include <linux/version.h>' || return 1
  elif [ -f "SukiSU-Ultra/kernel/kernel_includes.h" ]; then
    _pin_lvc_after "SukiSU-Ultra/kernel/kernel_includes.h" '#include <linux/version.h>' || return 1
    _pin_lvc_before "SukiSU-Ultra/kernel/kernel_includes.h" '// versioned / conditional' || return 1
    _pin_lvc_after "SukiSU-Ultra/kernel/kernel_includes.h" '#include <linux/lsm_hooks.h>' || return 1
    _pin_lvc_after "SukiSU-Ultra/kernel/include/arch.h" '#include <linux/version.h>' || return 1
    _pin_lvc_after "SukiSU-Ultra/kernel/manager/pkg_observer_compat.h" '#include <linux/version.h>' || return 1
    _pin_lvc_after "SukiSU-Ultra/kernel/extension/dynamic_sig_fallback.c" '#include <linux/version.h>' || return 1
    _pin_lvc_after "SukiSU-Ultra/kernel/extension/cpu_spoof.c" '#include <linux/version.h>' || return 1
    _pin_lvc_after "SukiSU-Ultra/kernel/extension/kpm/compact.c" '#include "compact.h"' || return 1
    _pin_lvc_after "SukiSU-Ultra/kernel/extension/kpm/super_access.c" '#include <linux/kprobes.h>' || return 1
    _pin_lvc_after "SukiSU-Ultra/kernel/feature/mount_hide.c" '#include <linux/types.h>' || return 1
    _pin_lvc_after "SukiSU-Ultra/kernel/feature/selinux_hide.c" '#include "objsec.h"' || return 1
    _pin_lvc_after "SukiSU-Ultra/kernel/infra/symbol_resolver.c" '#include "infra/symbol_resolver.h"' || return 1
    _pin_lvc_after "SukiSU-Ultra/kernel/preinit/preinit.c" '#include <linux/version.h>' || return 1
  else
    echo "[FAIL] _pin_sksu_lvc: neither prelude.h nor kernel_includes.h found"
    return 1
  fi
}

_pin_ksun_lvc() {
  # KernelSU-Next takes the 6.12 LSM static_call path under the release spoof.
  # Pin the shared headers FIRST: include/arch.h and include/util.h both
  # include <linux/version.h> and are included by nearly every KSU .c file.
  # Without these pins, a <linux/version.h> include downstream re-defines
  # LINUX_VERSION_CODE to the spoofed 6.12 and version-gated code (e.g. the
  # ksu_avc_has_perm_compat selector added upstream 2026-11-28) compiles
  # against the wrong kernel API surface.
  _pin_lvc_after "KernelSU-Next/kernel/include/arch.h" '#include <linux/version.h>' || return 1
  _pin_lvc_after "KernelSU-Next/kernel/include/util.h" '#include <linux/version.h>' || return 1
  _pin_lvc_after "KernelSU-Next/kernel/hook/lsm_hook.h" '#include <linux/version.h>' || return 1
  _pin_lvc_after "KernelSU-Next/kernel/hook/lsm_hook.c" '#include "klog.h" // IWYU pragma: keep' || return 1
  _pin_lvc_after "KernelSU-Next/kernel/infra/file_wrapper.c" '#include "infra/file_wrapper.h"' || return 1
  _pin_lvc_after "KernelSU-Next/kernel/extras.c" '#include "arch.h"' || return 1
  _pin_lvc_after "KernelSU-Next/kernel/feature/selinux_hide.c" '#include "hook/lsm_hook.h"' || return 1
  _pin_lvc_after "KernelSU-Next/kernel/infra/seccomp_cache.c" '#include "infra/seccomp_cache.h"' || return 1
  _pin_lvc_after "KernelSU-Next/kernel/infra/symbol_resolver.c" '#include "infra/symbol_resolver.h"' || return 1
  _pin_lvc_after "KernelSU-Next/kernel/manager/apk_sign.c" '#include <linux/version.h>' || return 1
  _pin_lvc_after "KernelSU-Next/kernel/manager/pkg_observer.c" '#include "manager/throne_tracker.h"' || return 1
  _pin_lvc_after "KernelSU-Next/kernel/manager/throne_tracker.c" '#include "manager/throne_tracker.h"' || return 1
  _pin_lvc_after "KernelSU-Next/kernel/policy/app_profile.c" '#include "hook/tp_marker.h"' || return 1
  _pin_lvc_after "KernelSU-Next/kernel/selinux/rules.c" '#include "xfrm.h"' || return 1
  _pin_lvc_after "KernelSU-Next/kernel/selinux/sepolicy.c" '#include "ss/symtab.h"' || return 1
  _pin_lvc_after "KernelSU-Next/kernel/compat/samsung_kdp.c" '#include <linux/version.h>' || return 1
}

if [ "$KSU_TYPE" = "ksun" ]; then
  rm -rf ./KernelSU ./drivers/kernelsu ./KernelSU-Next
  curl -LSs "https://raw.githubusercontent.com/pershoot/KernelSU-Next/dev-susfs/kernel/setup.sh" \
    | bash -s dev-susfs
  [ -d "KernelSU-Next" ] || { echo "[ERROR] KernelSU-Next not found"; exit 1; }

  cd KernelSU-Next
  git fetch --tags 2>/dev/null || true
  _checkout_pin "." "${KSUN_TAG_PIN:-}" "KSU-Next"
  KSUN_TAG=$(git describe --tags --abbrev=0 2>/dev/null || echo "unknown")
  KSUN_SHA=$(git rev-parse HEAD)
  echo "KSUN_TAG=$KSUN_TAG"    >> "${GITHUB_ENV:-/dev/null}"
  echo "KSUN_SHA=$KSUN_SHA"    >> "${GITHUB_ENV:-/dev/null}"
  echo "$KSUN_TAG"                  > "$WORK_DIR/ksun_tag.txt"
  echo "$KSUN_SHA"                  > "$WORK_DIR/ksun_sha.txt"
  _ksun_ver=$(grep -rh "^#define KSU_VERSION\b" kernel/ 2>/dev/null \
  | awk 'NR==1{print $NF}' | tr -d '[:space:]')
  echo "${_ksun_ver:-}" > "$WORK_DIR/ksun_version.txt"
  cd ..

  # SUSFS - simonpunk gki-android13-5.15 branch (compatible with KSU-Next)
  _clone_susfs
  _apply_susfs_patches
  if [ "$_SPOOF_ACTIVE" -eq 1 ]; then
    _pin_susfs_lvc
    _pin_ksun_lvc
  else
    echo "[SKIP] LINUX_VERSION_CODE pins: tree is not spoofed"
  fi
  _fix_susfs_log_rl_stubs || exit 1
  _fix_susfs_fake_state

  _inject_susfs_init "KernelSU-Next/kernel/ksu.c"
  _link_ksu_driver "KernelSU-Next"
  rm -rf susfs4ksu


elif [ "$KSU_TYPE" = "sksu" ]; then
  rm -rf ./KernelSU ./drivers/kernelsu ./SukiSU-Ultra

  _sukisu_repo="${SUKISU_REPO_URL:-https://git.zako.shirkneko.top:20004/shirkneko/SukiSU}"
  _sukisu_branch="${SUKISU_BRANCH:-builtin}"
  _sukisu_ref=""
  if [ -n "${SUKISU_REF:-}" ]; then
    _is_sha "$SUKISU_REF" || { echo "[ERROR] SUKISU_REF must be a 40-character commit SHA"; exit 1; }
    _sukisu_ref="$SUKISU_REF"
  elif [ -n "${SKSU_TAG_PIN:-}" ]; then
    if _is_sha "$SKSU_TAG_PIN"; then
      _sukisu_ref="$SKSU_TAG_PIN"
    elif [ -z "${SUKISU_BRANCH:-}" ]; then
      _sukisu_branch="$SKSU_TAG_PIN"
    fi
  fi
  echo "[SUKISU] repo=$_sukisu_repo branch=$_sukisu_branch ref=${_sukisu_ref:-none}"
  rm -rf SukiSU-Ultra
  if [ -n "$_sukisu_ref" ]; then
    # Pinned verify-gate run: honor the pin exactly, no timeout fallback.
    git clone --depth=1 --branch "$_sukisu_branch" \
      "$_sukisu_repo" SukiSU-Ultra
  elif timeout 300 git clone --depth=1 --branch "$_sukisu_branch" \
      "$_sukisu_repo" SukiSU-Ultra 2>/dev/null; then
    echo "[OK] SukiSU-Ultra cloned from $_sukisu_repo"
  else
    echo "[FALLBACK] clone timed out or failed; retrying from GitHub mirror"
    rm -rf SukiSU-Ultra
    git clone --depth=1 --branch "$_sukisu_branch" \
      "https://github.com/SukiSU-Ultra/SukiSU-Ultra.git" SukiSU-Ultra
    SUKISU_FROM_MIRROR=1
  fi
  [ -d "SukiSU-Ultra" ] || { echo "[ERROR] SukiSU-Ultra not found"; exit 1; }

  cd SukiSU-Ultra
  # git fetch --tags against the Forgejo instance can stall for ~20 min;
  # tags are only used for git describe, so bound it hard.
  timeout 60 git fetch --tags 2>/dev/null || true
  if [ -n "$_sukisu_ref" ]; then
    _checkout_pin "." "$_sukisu_ref" "SukiSU Nova"
  fi
  SKSU_TAG=$(git describe --tags --exact-match HEAD 2>/dev/null | tr -d '[:space:]')
  SKSU_TAG=${SKSU_TAG:-$(git describe --tags --abbrev=0 HEAD 2>/dev/null | tr -d '[:space:]')}
  _sksu_short=$(git rev-parse --short=8 HEAD 2>/dev/null || echo "")
  if [ -z "$SKSU_TAG" ] || [ "$SKSU_TAG" = "unknown" ]; then
    _latest_tag=$(git tag -l "v*" --sort=-v:refname 2>/dev/null | head -1 | tr -d '[:space:]')
    SKSU_TAG="${_latest_tag:-v4.3.0-r2}-${_sksu_short}@builtin"
  fi
  SKSU_SHA=$(git rev-parse HEAD)
  echo "SKSU_TAG=$SKSU_TAG"  >> "${GITHUB_ENV:-/dev/null}"
  echo "SKSU_SHA=$SKSU_SHA"  >> "${GITHUB_ENV:-/dev/null}"
  echo "$SKSU_TAG"                > "$WORK_DIR/sksu_tag.txt"
  echo "$SKSU_SHA"                > "$WORK_DIR/sksu_sha.txt"
  _sksu_ver=$(grep -rh "^#define KSU_VERSION\b" kernel/ 2>/dev/null \
    | awk 'NR==1{print $NF}' | tr -d '[:space:]')
  if [ -z "$_sksu_ver" ]; then
    _count=$(git rev-list --count HEAD 2>/dev/null || echo "")
    if [ -n "$_count" ]; then
      _sksu_ver=$((40000 + _count - 2815))
    fi
  fi
  echo "${_sksu_ver:-41179}" > "$WORK_DIR/sksu_version.txt"
  cd ..
  # Apply SUSFS to kernel tree; SukiSU builtin branch has native SUSFS support
  _clone_susfs
  _apply_susfs_patches
  if [ "$_SPOOF_ACTIVE" -eq 1 ]; then
    _pin_susfs_lvc
    _pin_sksu_lvc || exit 1
  else
    echo "[SKIP] LINUX_VERSION_CODE pins: tree is not spoofed"
  fi
  _fix_susfs_log_rl_stubs || exit 1
  _link_ksu_driver "SukiSU-Ultra/kernel"
  rm -rf susfs4ksu
fi

echo "[OK] KSU setup complete: $KSU_TYPE"

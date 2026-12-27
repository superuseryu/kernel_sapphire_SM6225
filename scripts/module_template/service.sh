#!/system/bin/sh
# service.sh — runs after boot_completed. The ROM's late init (init.rc)
# resets scaling_governor to its walt default, and mi_thermal re-clamps
# FREQ_QOS_MAX to a low cold-state tier (see the cap lift below).
# Wait for boot_completed then sleep to outlast ROM's late-init governor reset
until [ "$(getprop sys.boot_completed)" = "1" ]; do
  sleep 2
done
sleep 3
_SP=/data/adb/seiran
# Seiran Tune: saved pick if valid, else default
_pick() {
  _v=$(cat "$_SP/$1" 2>/dev/null)
  [ -n "$_v" ] && case " $(cat "$3" 2>/dev/null | tr -d '[]' | tr '\n' ' ') " in
    *" $_v "*) echo "$_v"; return;;
  esac
  echo "$2"
}
# Vorpal cpufreq governor — SM6225 has 2 fixed clusters (little: policy0, big: policy4)
_GV=$(_pick cpufreq vorpal /sys/devices/system/cpu/cpufreq/policy0/scaling_available_governors)
echo "$_GV" > /sys/devices/system/cpu/cpufreq/policy0/scaling_governor 2>/dev/null
echo "$_GV" > /sys/devices/system/cpu/cpufreq/policy4/scaling_governor 2>/dev/null

# Lift mi_thermal_interface's cold-state FREQ_QOS_MAX cap (root cause, Dec 13:
# OEM thermal engine writes a low default tier — big cluster stuck at 2400000
# vs cpuinfo 2803200 even cold; clamp is governor-independent PM QoS).
# This only lifts the COLD cap to the hardware max: the engine still re-limits
# via cpu_limits on real heat — that behavior is intentional and stays.
_L0MAX=$(cat /sys/devices/system/cpu/cpufreq/policy0/cpuinfo_max_freq 2>/dev/null)
_L4MAX=$(cat /sys/devices/system/cpu/cpufreq/policy4/cpuinfo_max_freq 2>/dev/null)
[ -n "$_L0MAX" ] && echo "cpu0 $_L0MAX" > /sys/class/thermal/thermal_message/cpu_limits 2>/dev/null
[ -n "$_L4MAX" ] && echo "cpu4 $_L4MAX" > /sys/class/thermal/thermal_message/cpu_limits 2>/dev/null

# zram primary — the ROM's init.qti.kernel.rc rewrites comp_algorithm to lz4 on
# sys.boot_completed=1 and swaps on right after; the post-fs-data write ran
# earlier on the still-uninitialised device and loses that race (last pre-swapon
# write becomes the default). Re-apply here, after the ROM's write: saved pick,
# else the kernel's compiled-in default (CONFIG_ZRAM_DEF_COMP). The reset dance
# is only run when the fresh swap is still nearly empty — at boot it is.
_ZT=$(_pick zram_comp "" /sys/block/zram0/comp_algorithm)
[ -z "$_ZT" ] && _ZT=$(zcat /proc/config.gz 2>/dev/null | sed -n 's/^CONFIG_ZRAM_DEF_COMP="\(.*\)"$/\1/p')
_ZN=$(sed -n 's/.*\[\([^]]*\)\].*/\1/p' /sys/block/zram0/comp_algorithm 2>/dev/null)
if [ -n "$_ZT" ] && [ "$_ZN" != "$_ZT" ]; then
  _ZU=$(awk '/zram0/{print $4}' /proc/swaps 2>/dev/null); _ZU=${_ZU:-0}
  _ZF=$(awk '/MemAvailable/{print $2}' /proc/meminfo 2>/dev/null); _ZF=${_ZF:-0}
  if [ "$_ZU" -lt 102400 ] && [ "$_ZF" -gt 262144 ]; then
    _ZS=$(cat /sys/block/zram0/disksize 2>/dev/null)
    if [ -n "$_ZS" ]; then
      _RC=$(_pick zram_recomp zstd /sys/block/zram0/recomp_algorithm)
      swapoff /dev/block/zram0 2>/dev/null
      echo 1 > /sys/block/zram0/reset 2>/dev/null
      echo "$_ZT" > /sys/block/zram0/comp_algorithm 2>/dev/null
      echo "algo=$_RC priority=1" > /sys/block/zram0/recomp_algorithm 2>/dev/null
      echo "$_ZS" > /sys/block/zram0/disksize 2>/dev/null
      mkswap /dev/block/zram0 2>/dev/null
      swapon /dev/block/zram0 2>/dev/null
    fi
  fi
fi
# PowerSuspend screen on/off is handled in-kernel since r155; zram is
# built into the kernel since r278 (the app Tune covers the rest).

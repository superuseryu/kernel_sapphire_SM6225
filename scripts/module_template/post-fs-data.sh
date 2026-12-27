MODDIR=${0%/*}
_SP=/data/adb/seiran
# Seiran Tune: saved pick if valid, else default
_pick() {
  _v=$(cat "$_SP/$1" 2>/dev/null)
  [ -n "$_v" ] && case " $(cat "$3" 2>/dev/null | tr -d '[]' | tr '\n' ' ') " in
    *" $_v "*) echo "$_v"; return;;
  esac
  echo "$2"
}
ZRAM_SYS=/sys/block/zram0

ORIG_MOD_DESCRIPTION=$(grep -m1 -E '^description=' ${MODDIR}/module.prop.orig | cut -d'=' -f2)
grep -vE '^description=' ${MODDIR}/module.prop.orig > ${MODDIR}/module.prop

set_status() {
	echo "description=[$1] $ORIG_MOD_DESCRIPTION" >> ${MODDIR}/module.prop
}

# zram/zsmalloc are built into the kernel (r278): no .ko loading here.
# zram0 exists from early init, so apply the saved picks now, before the
# native swapon runs.

_PC=$(_pick zram_comp "" ${ZRAM_SYS}/comp_algorithm)
[ -n "$_PC" ] && echo "$_PC" > ${ZRAM_SYS}/comp_algorithm 2>/dev/null
_RC=$(_pick zram_recomp zstd ${ZRAM_SYS}/recomp_algorithm)
echo "algo=$_RC priority=1" > ${ZRAM_SYS}/recomp_algorithm 2>/dev/null

# ADIOS I/O scheduler — storage devices only (dm/loop/ram don't support schedulers)
_IO=$(_pick io adios /sys/block/sda/queue/scheduler)
for dev in /sys/block/sd*/queue/scheduler; do
	echo "$_IO" > "$dev" 2>/dev/null
done

# Vorpal cpufreq governor — SM6225 has 2 fixed clusters (little: policy0, big: policy4)
# (service.sh re-applies after the ROM's late init.rc reset)
_GV=$(_pick cpufreq vorpal /sys/devices/system/cpu/cpufreq/policy0/scaling_available_governors)
echo "$_GV" > /sys/devices/system/cpu/cpufreq/policy0/scaling_governor 2>/dev/null
echo "$_GV" > /sys/devices/system/cpu/cpufreq/policy4/scaling_governor 2>/dev/null

# TCP congestion control — live sysctl, no race: applied at every boot from the
# saved pick (app saves /data/adb/seiran/tcp_cc). No default here: an empty or
# stale pick must never flip the kernel default (CONFIG_DEFAULT_BBR3).
_TCP=$(_pick tcp_cc "" /proc/sys/net/ipv4/tcp_available_congestion_control)
[ -n "$_TCP" ] && echo "$_TCP" > /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null

# Deep sleep fix — s2idle is correct suspend method for SM6225 (stock ROM default)
echo s2idle > /sys/power/mem_sleep 2>/dev/null

set_status "carrier active (zram built-in)"

sync

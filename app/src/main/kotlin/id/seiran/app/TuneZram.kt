package id.seiran.app

import com.topjohnwu.superuser.Shell

data class ZramPrimary(val list: List<String>, val now: String?, val saved: String?)

object TuneZram {
    private const val DIR = "/data/adb/seiran"
    private const val Z = "/sys/block/zram0"
    private const val D = "/dev/block/zram0"
    private const val MARGIN_KB = 262144L
    private val safe = Regex("^[A-Za-z0-9_.-]+$")

    @Volatile var err: String? = null

    private fun fail(m: String): Boolean {
        err = m
        return false
    }

    fun load(): ZramPrimary {
        val raw = Sys.read("$Z/comp_algorithm", true)
        val list = (raw ?: "").replace("[", " ").replace("]", " ")
            .split(Regex("\\s+")).filter { safe.matches(it) }.distinct()
        return ZramPrimary(list, Sys.active(raw), Sys.read("$DIR/zram_comp", true)?.trim())
    }

    private fun kb(key: String): Long? =
        Sys.read("/proc/meminfo", true)?.lineSequence()
            ?.firstOrNull { it.startsWith("$key:") }
            ?.split(Regex("\\s+"))?.getOrNull(1)?.toLongOrNull()

    // /proc/swaps columns: Filename Type Size Used Priority
    private fun swapUsedKb(): Long =
        Sys.read("/proc/swaps", true)?.lineSequence()
            ?.firstOrNull { it.contains("zram0") }
            ?.split(Regex("\\s+"))?.getOrNull(3)?.toLongOrNull() ?: 0L

    // comp_algorithm only changes on an uninitialised device (-EBUSY otherwise,
    // zram_drv.c __comp_algorithm_store): swapoff, reset, set algo, disksize,
    // mkswap, swapon. swapon always runs last.
    //
    // The pick is saved to $DIR/zram_comp because the ROM's init.qti.kernel.rc
    // rewrites comp_algorithm to lz4 at sys.boot_completed=1; the module's
    // service.sh re-applies the saved pick after that (same value = no dance).
    fun setPrimary(a: String, list: List<String>): Boolean {
        if (a !in list || !safe.matches(a)) return fail("\"$a\" is not in comp_algorithm")
        val now = Sys.active(Sys.read("$Z/comp_algorithm", true))
        if (a == now) {
            if (!Shell.cmd("mkdir -p $DIR", "echo $a > $DIR/zram_comp").exec().isSuccess) {
                return fail("cannot write the pick to $DIR/zram_comp")
            }
            return true
        }

        val avail = kb("MemAvailable") ?: return fail("Cannot read MemAvailable")
        val need = swapUsedKb() + MARGIN_KB
        if (avail < need) {
            // One retry: a transient spike (camera, cache flush) can fail the
            // check even though the rebuild would fit a second later.
            Thread.sleep(1500)
            val avail2 = kb("MemAvailable") ?: avail
            if (avail2 < need) {
                return fail(
                    "Not enough free RAM to rebuild swap safely: need ${need / 1024} MB, " +
                        "have ${avail2 / 1024} MB. Close background apps, or pick the " +
                        "recompress algo instead (applies on reboot, needs no RAM).",
                )
            }
        }

        val curSize = Sys.read("$Z/disksize", true)?.takeIf { safe.matches(it) } ?: "2G"
        val r = Sys.read("$DIR/zram_recomp", true)?.takeIf { safe.matches(it) }
            ?: Sys.active(Sys.read("$Z/recomp_algorithm", true))?.takeIf { safe.matches(it) }
        val rc = if (r != null) "echo \"algo=$r priority=1\" > $Z/recomp_algorithm && " else ""

        val off = Shell.cmd("if grep -q -E '^/dev/(block/)?zram0([[:space:]]|$)' /proc/swaps; then swapoff $D; fi").exec()
        if (!off.isSuccess) {
            return fail("swapoff failed: memory constrained or device busy")
        }

        Shell.cmd(
            "echo 1 > $Z/reset && { echo $a > $Z/comp_algorithm || true; } && " +
                "${rc}echo $curSize > $Z/disksize && mkswap $D; swapon $D",
        ).exec()

        val after = Sys.active(Sys.read("$Z/comp_algorithm", true))
        val swapOn = Sys.read("/proc/swaps", true)?.contains("zram0") == true
        if (after != a) {
            return fail("Switch failed (active: ${after ?: "?"})")
        }
        if (!swapOn) {
            return fail("Switched to $a, but swap is off. Check: cat /proc/swaps")
        }
        // Live switch verified; persist the pick so boot keeps it. A failed
        // save must surface: a stale legacy pick would resurrect at boot.
        if (!Shell.cmd("mkdir -p $DIR", "echo $a > $DIR/zram_comp").exec().isSuccess) {
            return fail("Switched to $a, but cannot save the pick to $DIR/zram_comp " +
                "(it would be lost at the next boot)")
        }

        return true
    }
}

package id.seiran.app

import com.topjohnwu.superuser.Shell

data class TuneState(
    val cpufreq: List<String>,
    val cpufreqNow: String?,
    val cpuidle: List<String>,
    val cpuidleNow: String?,
    val io: List<String>,
    val ioNow: String?,
    val recomp: List<String>,
    val recompNow: String?,
    val recompSaved: String?,
)

object Tune {
    private const val DIR = "/data/adb/seiran"
    private const val CPUFREQ = "/sys/devices/system/cpu/cpufreq"
    private const val CPUIDLE = "/sys/devices/system/cpu/cpuidle"
    private const val IO = "/sys/block/sda/queue/scheduler"
    private const val RECOMP = "/sys/block/zram0/recomp_algorithm"
    private val safe = Regex("^[A-Za-z0-9_.-]+$")

    // Last failure reason of a Tune setter, read by the UI after a failed pick.
    @Volatile var err: String? = null

    private fun fail(m: String): Boolean {
        err = m
        return false
    }

    private fun opts(raw: String?): List<String> =
        (raw ?: "").replace("[", " ").replace("]", " ")
            .split(Regex("\\s+")).filter { safe.matches(it) }.distinct()

    fun load(): TuneState {
        val io = Sys.read(IO, true)
        val rc = Sys.read(RECOMP, true)
        return TuneState(
            cpufreq = opts(Sys.read("$CPUFREQ/policy0/scaling_available_governors", true)),
            cpufreqNow = Sys.read("$CPUFREQ/policy0/scaling_governor", true),
            cpuidle = opts(Sys.read("$CPUIDLE/available_governors", true)),
            cpuidleNow = Sys.read("$CPUIDLE/current_governor", true),
            io = opts(io),
            ioNow = Sys.active(io),
            recomp = opts(rc),
            recompNow = Sys.active(rc),
            recompSaved = Sys.read("$DIR/zram_recomp", true),
        )
    }

    // value must be in the list read from sysfs and match the safe charset
    private fun valid(v: String, list: List<String>) = v in list && safe.matches(v)

    private fun save(name: String, v: String): Boolean =
        Shell.cmd("mkdir -p $DIR", "echo $v > $DIR/$name").exec().isSuccess

    fun setCpufreq(g: String, list: List<String>): Boolean {
        if (!valid(g, list)) return fail("\"$g\" is not in scaling_available_governors")

        // The list comes from policy0; the big cluster may expose a different
        // set. Switching policy0 alone can fail with -EBUSY while a policy
        // governor is busy; retry once — the ROM's NodeLooper also writes here.
        for (attempt in 1..2) {
            Shell.cmd(
                "echo $g > $CPUFREQ/policy0/scaling_governor",
                "if [ -d $CPUFREQ/policy4 ]; then echo $g > $CPUFREQ/policy4/scaling_governor; fi",
            ).exec()
            val ok0 = Sys.read("$CPUFREQ/policy0/scaling_governor", true) == g
            val p4 = Sys.read("$CPUFREQ/policy4/scaling_governor", true)
            val ok4 = p4 == null || p4 == g
            if (ok0 && ok4) return true // live-only: no pick file, survives no reboot
        }

        val now0 = Sys.read("$CPUFREQ/policy0/scaling_governor", true) ?: "?"
        val now4 = Sys.read("$CPUFREQ/policy4/scaling_governor", true) ?: "?"
        return fail("governor stayed at $now0 / $now4 (wanted $g); another app may be racing")
    }

    fun setCpuidle(g: String, list: List<String>): Boolean {
        if (!valid(g, list)) return fail("\"$g\" is not in available_governors")
        Shell.cmd("echo $g > $CPUIDLE/current_governor").exec()
        val ok = Sys.read("$CPUIDLE/current_governor", true) == g
        if (ok) return true // live-only: the module never consumed a cpuidle pick
        return fail("cpuidle governor is still ${Sys.read("$CPUIDLE/current_governor", true) ?: "?"}")
    }

    fun setIo(g: String, list: List<String>): Boolean {
        if (!valid(g, list)) return fail("\"$g\" is not in the scheduler list")
        Shell.cmd("for d in /sys/block/sd*/queue/scheduler; do echo $g > \$d; done").exec()
        val ok = Sys.active(Sys.read(IO, true)) == g
        if (ok) return true // live-only: no pick file, survives no reboot
        return fail("scheduler is still ${Sys.active(Sys.read(IO, true)) ?: "?"}")
    }

    // zram recomp algo can't change live; applied at next boot by the module's
    // post-fs-data script
    fun setRecomp(a: String, list: List<String>): Boolean {
        if (!valid(a, list)) return fail("\"$a\" is not in the recomp_algorithm list")
        if (!save("zram_recomp", a)) return fail("cannot write /data/adb/seiran/zram_recomp")
        return true
    }

    // Back to the module defaults: drop every legacy saved pick and re-apply the
    // live ones (defaults match service.sh / post-fs-data.sh). zram changes on reboot.
    fun reset(s: TuneState): Boolean {
        val ok = Shell.cmd(
            "rm -f $DIR/cpufreq $DIR/cpuidle $DIR/io $DIR/zram_comp $DIR/zram_recomp $DIR/tcp_cc",
        ).exec().isSuccess
        if (!ok) return fail("cannot clear the saved picks in $DIR")
        if ("vorpal" in s.cpufreq) {
            Shell.cmd(
                "echo vorpal > $CPUFREQ/policy0/scaling_governor",
                "if [ -d $CPUFREQ/policy4 ]; then echo vorpal > $CPUFREQ/policy4/scaling_governor; fi",
            ).exec()
        }
        if ("adios" in s.io) {
            Shell.cmd("for d in /sys/block/sd*/queue/scheduler; do echo adios > \$d; done").exec()
        }
        return true
    }
}

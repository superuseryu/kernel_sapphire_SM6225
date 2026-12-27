package id.seiran.app

import com.topjohnwu.superuser.Shell

data class TcpCc(val list: List<String>, val now: String?, val saved: String?)

object TuneTcp {
    private const val DIR = "/data/adb/seiran"
    private const val AVAIL = "/proc/sys/net/ipv4/tcp_available_congestion_control"
    private const val CUR = "/proc/sys/net/ipv4/tcp_congestion_control"
    private val safe = Regex("^[A-Za-z0-9_.-]+$")

    @Volatile var err: String? = null

    private fun fail(m: String): Boolean {
        err = m
        return false
    }

    fun load(): TcpCc {
        val avail = Sys.read(AVAIL, true)
        val list = (avail ?: "").split(Regex("\\s+")).filter { safe.matches(it) }.distinct()
        return TcpCc(
            list = list,
            now = Sys.read(CUR, true)?.trim(),
            saved = Sys.read("$DIR/tcp_cc", true)?.trim(),
        )
    }

    // tcp_congestion_control is writable live (no -EBUSY dance like zram):
    // new connections pick it up immediately, existing ones keep their algo.
    // Also saved to /data/adb/seiran/tcp_cc so the module re-applies it on
    // every boot — the ROM ships no init writer for this node, but a saved
    // pick makes the choice survive factory resets of the app.
    fun setCc(a: String, list: List<String>): Boolean {
        if (a !in list || !safe.matches(a)) return fail("\"$a\" is not in tcp_available_congestion_control")

        Shell.cmd("echo $a > $CUR").exec()
        val now = Sys.read(CUR, true)?.trim()
        if (now != a) {
            return fail(
                "sysctl stayed at ${now ?: "?"} — kernel refused it " +
                    "(not registered as a built-in algo in this build)",
            )
        }
        if (!Shell.cmd("mkdir -p $DIR", "echo $a > $DIR/tcp_cc").exec().isSuccess) {
            // live switch succeeded; the saved pick is best-effort
            return true
        }
        return true
    }

    fun clearSaved(): Boolean = Shell.cmd("rm -f $DIR/tcp_cc").exec().isSuccess
}

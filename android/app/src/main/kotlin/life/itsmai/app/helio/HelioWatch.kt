// its mAI life: the stay-connected service's own pulls and their watchdog. A pull while the app is closed goes to a
// queue on the phone (the app stores it when it opens next) and the strap's cursors move at once, so nothing waits
// on the strap for days. The watchdog notices readings that stopped coming while the strap is on the wrist: first it
// reads the nights again (a cursor that stepped past what the strap kept), then it tells you what to check.
// SPDX-License-Identifier: GPL-3.0-only
package life.itsmai.app.helio

import android.app.NotificationManager
import android.content.Context
import androidx.core.app.NotificationCompat
import life.itsmai.app.R
import org.json.JSONObject
import java.io.File
import java.time.Instant
import java.time.ZoneId

/** Pulls kept for the app, oldest first. Health data: in the app's no-backup files. */
internal object HelioQueue {
    private fun dir(c: Context) = File(c.applicationContext.noBackupFilesDir, "helio_queue").apply { mkdirs() }

    fun put(c: Context, data: Map<String, Any?>) {
        val f = File(dir(c), "${System.currentTimeMillis()}.json")
        val tmp = File(f.path + ".tmp")
        tmp.writeText(JSONObject(data).toString())
        tmp.renameTo(f)
    }

    /** The queued pulls as name → JSON text. */
    fun list(c: Context): List<Map<String, String>> =
        dir(c).listFiles { f -> f.name.endsWith(".json") }.orEmpty().sortedBy { it.name }
            .mapNotNull { f -> runCatching { mapOf("name" to f.name, "json" to f.readText()) }.getOrNull() }

    fun drop(c: Context, names: List<String>) {
        for (n in names) if (n.endsWith(".json") && !n.contains('/')) File(dir(c), n).delete()
    }
}

internal object HelioWatch {
    private const val PREFS = "helio_watch"
    private const val HOUR = 3600L

    /** Readings that should keep coming while the strap is worn: stress by day, the rest after a night. */
    private val KINDS = listOf("stress", "hrv", "spo2", "breath")

    private fun prefs(c: Context) = c.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** When the newest reading of [kind] was taken, epoch seconds; now when never seen, so a new strap isn't flagged. */
    fun seen(c: Context, kind: String, now: Long): Long {
        val p = prefs(c)
        if (!p.contains(kind)) p.edit().putLong(kind, now).apply()
        return p.getLong(kind, now)
    }

    /** Notes the newest reading per kind of one pull. */
    fun note(c: Context, data: Map<String, Any?>) {
        val e = prefs(c).edit()
        for (k in KINDS) {
            val newest = (data[k] as? List<*>)?.mapNotNull { ((it as? List<*>)?.firstOrNull() as? Number)?.toLong() }?.maxOrNull()
            if (newest != null && newest > prefs(c).getLong(k, 0)) e.putLong(k, newest)
        }
        e.apply()
    }

    /**
     * The kinds overdue now, for a strap that is connected and on the wrist: stress after [STRESS_GAP] in the day
     * (8:00 to 22:00), the night readings when the last night (ending this morning) brought none.
     */
    fun overdue(c: Context, now: Long, zone: ZoneId = ZoneId.systemDefault()): List<String> {
        val local = Instant.ofEpochSecond(now).atZone(zone)
        val out = mutableListOf<String>()
        if (local.hour in 8..21 && now - seen(c, "stress", now) > STRESS_GAP) out += "stress"
        // From 10:00 the night is over and synced; a reading from it is at most about 16 h old then.
        if (local.hour >= 10) {
            for (k in listOf("hrv", "spo2", "breath")) if (now - seen(c, k, now) > NIGHT_GAP) out += k
        }
        return out
    }

    /**
     * After a pull: when readings are overdue, the first time the nights (and stress) are read again; when they
     * still are after that, a notification says what to check, at most every 12 hours.
     */
    fun check(c: Context, addr: String) {
        val now = System.currentTimeMillis() / 1000
        if (HelioStrap.worn != true) return
        val late = overdue(c, now)
        val p = prefs(c)
        if (late.isEmpty()) {
            p.edit().remove("fixAt").apply()
            return
        }
        val fixAt = p.getLong("fixAt", 0)
        if (fixAt == 0L) {
            HelioStrap.log("watch: no ${late.joinToString()} lately, reading the last nights again")
            HelioStrap.rereadNights(c, addr)
            HelioStrap.rewindStress(c, addr)
            p.edit().putLong("fixAt", now).apply()
            return
        }
        if (now - fixAt < HOUR) return
        if (now - p.getLong("toldAt", 0) < 12 * HOUR) return
        HelioStrap.log("watch: still no ${late.joinToString()}, telling")
        p.edit().putLong("toldAt", now).apply()
        tell(c, late)
    }

    private fun tell(c: Context, late: List<String>) = runCatching {
        HelioLink.channels(c)
        val names = late.joinToString(", ") { HelioLink.text(c, "gap_$it") }
        val text = HelioLink.text(c, "gap_text").replace("{what}", names)
        val n = NotificationCompat.Builder(c, HelioLink.CH_WEAR)
            .setSmallIcon(R.drawable.ic_stat_notify)
            .setContentTitle(HelioLink.text(c, "gap_title").replace("{what}", names))
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setAutoCancel(true)
            .setContentIntent(HelioLink.openApp(c, NOTIFICATION_ID))
            .build()
        c.getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, n)
    }

    private const val STRESS_GAP = 4 * HOUR
    private const val NIGHT_GAP = 26 * HOUR
    private const val NOTIFICATION_ID = 7102
}

// its mAI life (experimental): latent rest stress, live. After each background pull the strap service runs the
// app's rule (lib/features/experimental/data/rest_stress.dart) over the new minutes: still for 10 minutes (no
// steps), heart rate at baseline + delta or HRV under baseline by the drop share for 5 minutes in a row, then 20
// minutes of quiet. The baseline comes from the app. An event that is still recent gets a soft buzz on the strap
// and a quiet notification with one small thing to do.
// SPDX-License-Identifier: GPL-3.0-only
package life.itsmai.app.helio

import android.app.NotificationManager
import android.content.Context
import androidx.core.app.NotificationCompat
import life.itsmai.app.R
import org.json.JSONObject
import java.io.File

internal object HelioRestStress {
    private fun file(c: Context) = File(c.applicationContext.noBackupFilesDir, "rest_stress")
    private fun prefs(c: Context) = c.applicationContext.getSharedPreferences("helio_rest_stress", Context.MODE_PRIVATE)

    fun configure(c: Context, m: Map<*, *>) {
        if (m["on"] != true) {
            file(c).delete()
            return
        }
        file(c).writeText(JSONObject(m.mapKeys { "${it.key}" }).toString())
    }

    private fun config(c: Context): JSONObject? =
        runCatching { JSONObject(file(c).readText()) }.getOrNull()?.takeIf { it.optBoolean("on") && it.has("baseHr") }

    private fun rows(data: Map<String, Any?>, key: String): List<List<Number>> =
        (data[key] as? List<*>).orEmpty().mapNotNull { r -> (r as? List<*>)?.mapNotNull { it as? Number } }

    /** Runs the rule over [data]'s minutes; true when an event was raised now. */
    fun check(c: Context, data: Map<String, Any?>): Boolean {
        val cfg = config(c) ?: return false
        val baseHr = cfg.getDouble("baseHr")
        val baseHrv = if (cfg.has("baseHrv")) cfg.getDouble("baseHrv") else null
        val delta = cfg.optInt("hrDelta", 9)
        val drop = cfg.optDouble("hrvDrop", 0.2)
        val still = cfg.optInt("still", 10)
        val hold = cfg.optInt("hold", 5)
        val cooldown = cfg.optInt("cooldown", 20)

        // Epoch minute → heart rate, steps, HRV.
        val hr = sortedMapOf<Long, Double>()
        for (r in rows(data, "hrMinutes")) if (r.size >= 2) hr[r[0].toLong()] = r[1].toDouble()
        val steps = HashMap<Long, Int>()
        for (r in rows(data, "minutes")) if (r.size >= 2) steps[r[0].toLong() / 60] = r[1].toInt()
        val hrv = HashMap<Long, Double>()
        for (r in rows(data, "hrv")) if (r.size >= 2 && r[1].toDouble() > 0) hrv[r[0].toLong() / 60] = r[1].toDouble()

        val p = prefs(c)
        var last = p.getLong("last", 0L)
        var stillRun = p.getInt("still", 0)
        var raised = p.getInt("raised", 0)
        var lastAlert = p.getLong("alert", 0L)
        val nowMin = System.currentTimeMillis() / 60_000
        var fire: Pair<Long, Double>? = null
        for ((m, bpm) in hr) {
            if (m <= last) continue
            if (m != last + 1) { stillRun = 0; raised = 0 }
            last = m
            if ((steps[m] ?: 0) > 0) { stillRun = 0; raised = 0; continue }
            stillRun++
            val byHr = bpm >= baseHr + delta
            val byHrv = baseHrv != null && hrv[m]?.let { it <= baseHrv * (1 - drop) } == true
            raised = if (byHr || byHrv) raised + 1 else 0
            if (stillRun >= still && raised >= hold && m - lastAlert >= cooldown) {
                lastAlert = m
                raised = 0
                // Only while it may still be going on.
                if (nowMin - m <= RECENT_MIN) fire = m to bpm
            }
        }
        p.edit().putLong("last", last).putInt("still", stillRun).putInt("raised", raised).putLong("alert", lastAlert).apply()
        val (minute, bpm) = fire ?: return false
        HelioStrap.log("rest stress: still ${stillRun} min, ${bpm.toInt()} bpm over ${baseHr.toInt()} at minute $minute")
        if (cfg.optBoolean("notify", true)) notify(c, bpm.toInt(), baseHr.toInt())
        return cfg.optBoolean("buzz", true)
    }

    private fun notify(c: Context, bpm: Int, base: Int) = runCatching {
        HelioLink.channels(c)
        val title = HelioLink.text(c, "rest_title")
        val text = HelioLink.text(c, "rest_text").replace("{bpm}", "$bpm").replace("{base}", "$base")
        val n = NotificationCompat.Builder(c, HelioLink.CH_WEAR)
            .setSmallIcon(R.drawable.ic_stat_notify)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setSilent(true)
            .setAutoCancel(true)
            .setTimeoutAfter(20 * 60_000L)
            .setContentIntent(HelioLink.openApp(c, NOTIFICATION_ID))
            .build()
        c.getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, n)
    }

    /** A soft double tap: noticeable on the wrist, not to the table. */
    val PATTERN = listOf(120, 400, 120)

    private const val RECENT_MIN = 15L
    private const val NOTIFICATION_ID = 7103
}

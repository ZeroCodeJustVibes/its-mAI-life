// its mAI life: what the Helio Strap does without the app open: stay connected, buzz for the phone's notifications
// and calls, show the strap's health alerts and remind when it is off the wrist. Settings live here, on the native
// side, so they work while Flutter isn't running. The ideas follow unstrap (github.com/sayed0am/unstrap, MIT).
// SPDX-License-Identifier: GPL-3.0-only
package life.itsmai.app.helio

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.SharedPreferences
import androidx.core.app.NotificationCompat
import life.itsmai.app.R
import org.json.JSONObject
import org.openstrap.protocol.services.HealthAlert
import java.io.File
import java.time.LocalTime

object HelioLink {
    private const val PREFS = "helio_link"

    /** Vibrate and pause milliseconds, as unstrap's patterns. */
    val PATTERNS: Map<String, List<Int>> = mapOf(
        "one" to listOf(200),
        "two" to listOf(150, 150, 150),
        "three" to listOf(120, 120, 120, 120, 120),
        "long" to listOf(600),
    )

    private fun prefs(c: Context): SharedPreferences = c.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    // ---- The strap's address and key: in the no-backup folder, so they never leave the phone. ----

    private fun credsFile(c: Context) = File(c.applicationContext.noBackupFilesDir, "helio_strap")

    fun creds(c: Context): Pair<String, String>? = runCatching {
        val lines = credsFile(c).readLines()
        if (lines.size >= 2 && lines[0].isNotBlank() && lines[1].isNotBlank()) lines[0] to lines[1] else null
    }.getOrNull()

    fun setCreds(c: Context, address: String, key: String) {
        if (creds(c) == (address to key)) return
        runCatching { credsFile(c).writeText("$address\n$key\n") }
    }

    fun clearCreds(c: Context) {
        runCatching { credsFile(c).delete() }
    }

    // ---- Settings ----

    private val BOOLS = mapOf(
        "stay" to false, "notify" to false, "calls" to false, "quiet" to false, "quietCalls" to true,
        "healthAlerts" to true, "wearReminder" to false,
    )
    private val INTS = mapOf("quietFrom" to 22 * 60, "quietTo" to 7 * 60, "callLength" to 0, "pullEvery" to 15)
    private val STRINGS = mapOf("pattern" to "two", "callStyle" to "steady")

    fun bool(c: Context, k: String) = prefs(c).getBoolean(k, BOOLS[k] ?: false)
    fun int(c: Context, k: String) = prefs(c).getInt(k, INTS[k] ?: 0)
    fun string(c: Context, k: String) = prefs(c).getString(k, STRINGS[k]) ?: STRINGS[k].orEmpty()

    fun pattern(c: Context): List<Int> = PATTERNS[string(c, "pattern")] ?: PATTERNS.getValue("two")

    fun muted(c: Context): Set<String> = prefs(c).getStringSet("muted", emptySet()) ?: emptySet()

    /** The apps whose notifications reached the listener, package → label, so the user can mute each. */
    fun seenApps(c: Context): Map<String, String> = runCatching {
        val o = JSONObject(prefs(c).getString("seen", "{}") ?: "{}")
        o.keys().asSequence().associateWith { o.getString(it) }
    }.getOrDefault(emptyMap())

    fun noteApp(c: Context, pkg: String) {
        val seen = seenApps(c)
        if (pkg in seen) return
        val label = runCatching {
            val pm = c.packageManager
            pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString()
        }.getOrDefault(pkg)
        prefs(c).edit().putString("seen", JSONObject(seen + (pkg to label)).toString()).apply()
    }

    fun settings(c: Context): Map<String, Any?> =
        BOOLS.keys.associateWith { bool(c, it) } +
            INTS.keys.associateWith { int(c, it) } +
            STRINGS.keys.associateWith { string(c, it) } +
            mapOf(
                "muted" to muted(c).toList(),
                "apps" to seenApps(c).map { (p, l) -> mapOf("package" to p, "label" to l) }.sortedBy { (it["label"] as String).lowercase() },
                "access" to HelioAlerts.hasAccess(c),
                "running" to HelioService.running,
                "worn" to HelioStrap.worn,
            )

    /** Writes the changed settings; returns the keys that changed. */
    fun update(c: Context, changes: Map<*, *>): Set<String> {
        val e = prefs(c).edit()
        val changed = mutableSetOf<String>()
        for ((k, v) in changes) {
            val key = k as? String ?: continue
            when {
                key in BOOLS && v is Boolean -> if (bool(c, key) != v) { e.putBoolean(key, v); changed += key }
                key in INTS && v is Number -> if (int(c, key) != v.toInt()) { e.putInt(key, v.toInt()); changed += key }
                key in STRINGS && v is String -> if (string(c, key) != v) { e.putString(key, v); changed += key }
                key == "muted" && v is List<*> -> { e.putStringSet(key, v.filterIsInstance<String>().toSet()); changed += key }
                key == "texts" && v is Map<*, *> -> e.putString(key, JSONObject(v.mapKeys { "${it.key}" }).toString())
            }
        }
        e.apply()
        return changed
    }

    /** Whether quiet hours cover now. */
    fun quietNow(c: Context): Boolean {
        if (!bool(c, "quiet")) return false
        val now = LocalTime.now().let { it.hour * 60 + it.minute }
        val from = int(c, "quietFrom")
        val to = int(c, "quietTo")
        return if (from <= to) now in from until to else now >= from || now < to
    }

    // ---- Texts, in the app's language: Flutter hands them over, English until then. ----

    private val DEFAULT_TEXTS = mapOf(
        "link_title" to "Helio Strap", "link_on" to "Connected", "link_off" to "Looking for the strap",
        "link_pulled" to "data {t}", "link_every" to "every {n} min",
        "gap_title" to "No {what} from the strap", "gap_stress" to "stress", "gap_hrv" to "HRV", "gap_spo2" to "blood oxygen",
        "gap_breath" to "breathing",
        "rest_title" to "A moment of restlessness",
        "rest_text" to "Sitting still, your heart is at {bpm} (sitting usually {base}). Three slow breaths out, feet on the floor, shoulders down; or stand up for a minute.",
        "gap_text" to "The strap is on your wrist but sent no {what} for a while, also after reading again. Check that no workout is running on the strap, that stress and blood oxygen are on under Measurement, and that it sits snug a finger above the wrist bone. Restarting the strap often helps.",
        "wear_title" to "Helio Strap is off your wrist", "wear_text" to "Put it back on so it keeps measuring.",
        "alert_1" to "Your heart rate is high: {v} bpm", "alert_2" to "Your heart rate is low: {v} bpm",
        "alert_3" to "Your stress is high: {v}", "alert_4" to "Your blood oxygen is low: {v} %",
        "alert_5" to "The strap noticed an irregular rhythm", "alert_title" to "Helio Strap health alert",
        "ch_link" to "Strap connection", "ch_health" to "Strap health alerts", "ch_wear" to "Strap off the wrist",
    )

    fun text(c: Context, k: String): String {
        val stored = runCatching { JSONObject(prefs(c).getString("texts", "{}") ?: "{}").optString(k) }.getOrNull()
        return stored?.takeIf { it.isNotEmpty() } ?: DEFAULT_TEXTS[k].orEmpty()
    }

    // ---- Notifications ----

    const val CH_LINK = "helio_link"
    private const val CH_HEALTH = "helio_health"
    const val CH_WEAR = "helio_wear"
    private const val WEAR_ID = 7101
    private const val ALERT_BASE = 7110

    fun channels(c: Context) {
        val nm = c.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CH_LINK, text(c, "ch_link"), NotificationManager.IMPORTANCE_MIN))
        nm.createNotificationChannel(NotificationChannel(CH_HEALTH, text(c, "ch_health"), NotificationManager.IMPORTANCE_HIGH))
        nm.createNotificationChannel(NotificationChannel(CH_WEAR, text(c, "ch_wear"), NotificationManager.IMPORTANCE_DEFAULT))
    }

    fun openApp(c: Context, code: Int): PendingIntent? = c.packageManager.getLaunchIntentForPackage(c.packageName)?.let {
        PendingIntent.getActivity(c, code, it, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }

    /** The strap's own alert (it raises only those switched on in its health settings). One per kind, replaced by the next. */
    fun showAlert(c: Context, alert: HealthAlert) {
        if (!bool(c, "healthAlerts")) return
        channels(c)
        val now = System.currentTimeMillis() / 1000
        val at = alert.timestamp.takeIf { it in MIN_EPOCH..now + 86_400 } ?: now
        val n = NotificationCompat.Builder(c, CH_HEALTH)
            .setSmallIcon(R.drawable.ic_stat_notify)
            .setContentTitle(text(c, "alert_title"))
            .setContentText(text(c, "alert_${alert.type.code}").replace("{v}", "${alert.value}"))
            .setWhen(at * 1000)
            .setShowWhen(true)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setAutoCancel(true)
            .setContentIntent(openApp(c, ALERT_BASE + alert.type.code))
            .build()
        runCatching { c.getSystemService(NotificationManager::class.java).notify(ALERT_BASE + alert.type.code, n) }
    }

    @Volatile private var wearShown = false

    /** Posted once per off-wrist stretch, cleared when it is back on or no longer known. */
    fun wear(c: Context, worn: Boolean?) {
        val nm = c.getSystemService(NotificationManager::class.java)
        if (worn == false && bool(c, "wearReminder")) {
            if (wearShown) return
            channels(c)
            val n = NotificationCompat.Builder(c, CH_WEAR)
                .setSmallIcon(R.drawable.ic_stat_notify)
                .setContentTitle(text(c, "wear_title"))
                .setContentText(text(c, "wear_text"))
                .setCategory(NotificationCompat.CATEGORY_REMINDER)
                .setOnlyAlertOnce(true)
                .setContentIntent(openApp(c, WEAR_ID))
                .build()
            runCatching { nm.notify(WEAR_ID, n) }
            wearShown = true
        } else if (wearShown) {
            nm.cancel(WEAR_ID)
            wearShown = false
        }
    }

    private const val MIN_EPOCH = 1_704_067_200L // 2024-01-01
}

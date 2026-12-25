// its mAI life: the strap service's own writes into InfluxDB while the app is closed: each background pull's
// readings by the minute (heart rate, stress, HRV, blood oxygen, breathing, skin temperature, activity) in the
// same measurements, fields and times as the app's sync (lib/features/sync/data/influx_sync.dart), so the app's
// later write of the same minutes overwrites them instead of doubling. The config (with its token) is kept in
// the app's no-backup files.
// SPDX-License-Identifier: GPL-3.0-only
package life.itsmai.app.helio

import android.content.Context
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.zip.GZIPOutputStream

internal object HelioInflux {
    private fun file(c: Context) = File(c.applicationContext.noBackupFilesDir, "influx")

    /** Keeps [m] (url, org, bucket, token, on), or forgets it when empty or off. */
    fun configure(c: Context, m: Map<*, *>) {
        if (m["on"] != true || m["token"] == null) {
            file(c).delete()
            return
        }
        file(c).writeText(JSONObject(m.mapKeys { "${it.key}" }).toString())
    }

    private fun config(c: Context): JSONObject? = runCatching { JSONObject(file(c).readText()) }.getOrNull()
        ?.takeIf { it.optBoolean("on") && it.optString("url").startsWith("https://") && it.optString("token").isNotEmpty() }

    private fun esc(s: String) = s.replace("\\", "\\\\").replace(",", "\\,").replace("=", "\\=").replace(" ", "\\ ")

    private fun num(v: Number) = v.toDouble().toString()

    private fun rows(data: Map<String, Any?>, key: String): List<List<Number>> =
        (data[key] as? List<*>).orEmpty().mapNotNull { r -> (r as? List<*>)?.mapNotNull { it as? Number } }

    /** The line protocol points of one pull. Times are whole minutes, as the app keeps them. */
    fun lines(data: Map<String, Any?>): List<String> {
        val out = mutableListOf<String>()
        fun minute(sec: Long) = sec - Math.floorMod(sec, 60L)
        for (r in rows(data, "hrMinutes")) {
            if (r.size < 4) continue
            out += "heart_rate avg=${num(r[1])},low=${num(r[2])},high=${num(r[3])} ${r[0].toLong() * 60}"
        }
        fun series(key: String, field: String, positive: Boolean = false) {
            for (r in rows(data, key)) {
                if (r.size < 2) continue
                val v = r[1].toDouble()
                if (positive && v < 0) continue
                out += "strap $field=${num(v)} ${minute(r[0].toLong())}"
            }
        }
        series("stress", "stress")
        series("hrv", "hrv", positive = true)
        series("breath", "breathing")
        series("temp", "skin")
        for (r in rows(data, "spo2")) {
            if (r.size < 2) continue
            val kind = if (r.size > 2) r[2].toInt() else 1
            out += "strap,spo2_kind=${esc("$kind")} spo2=${num(r[1])} ${minute(r[0].toLong())}"
        }
        // [time, steps, kcal, cm, floors]
        for (r in rows(data, "extended")) {
            if (r.size < 5) continue
            out += "activity kcal=${num(r[2])},meters=${num(r[3].toDouble() / 100)},floors=${num(r[4])} ${minute(r[0].toLong())}"
        }
        // [time, steps, heart rate, mode, intensity]
        for (r in rows(data, "minutes")) {
            if (r.size < 2) continue
            out += "activity steps=${num(r[1])} ${minute(r[0].toLong())}"
        }
        return out
    }

    /** Writes [data] when a config is kept; false when it couldn't. */
    fun push(c: Context, data: Map<String, Any?>): Boolean {
        val cfg = config(c) ?: return true
        val lines = lines(data)
        if (lines.isEmpty()) return true
        val base = cfg.optString("url").trimEnd('/')
        val q = buildList {
            cfg.optString("org").takeIf { it.isNotEmpty() }?.let { add("org=" + URLEncoder.encode(it, "UTF-8")) }
            add("bucket=" + URLEncoder.encode(cfg.optString("bucket"), "UTF-8"))
            add("precision=s")
        }.joinToString("&")
        for (part in lines.chunked(CHUNK)) {
            val conn = URL("$base/api/v2/write?$q").openConnection() as HttpURLConnection
            try {
                conn.requestMethod = "POST"
                conn.connectTimeout = 15_000
                conn.readTimeout = 60_000
                conn.doOutput = true
                conn.setRequestProperty("Authorization", "Token " + cfg.optString("token"))
                conn.setRequestProperty("Content-Type", "text/plain; charset=utf-8")
                conn.setRequestProperty("Content-Encoding", "gzip")
                GZIPOutputStream(conn.outputStream).use { it.write(part.joinToString("\n").toByteArray()) }
                val code = conn.responseCode
                if (code !in 200..299) {
                    HelioStrap.log("influx: HTTP $code")
                    return false
                }
            } finally {
                conn.disconnect()
            }
        }
        HelioStrap.log("influx: ${lines.size} points")
        return true
    }

    private const val CHUNK = 5000
}

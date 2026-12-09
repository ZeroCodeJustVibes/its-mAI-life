// its mAI life: firmware updates for the Helio Strap. Asks Zepp's update server with the user's own sign-in (only
// when the user asks), downloads the parts it offers, checks their MD5 and installs them one DFU transfer each.
// Adapted from unstrap (github.com/sayed0am/unstrap, MIT): app/.../firmware/FirmwareCloud.kt and the install in
// StrapManager.kt.
// SPDX-License-Identifier: GPL-3.0-only
package life.itsmai.app.helio

import android.content.Context
import android.os.PowerManager
import org.json.JSONObject
import org.openstrap.protocol.firmware.DfuProgress
import org.openstrap.protocol.firmware.FirmwareType
import org.openstrap.protocol.services.SettingsCodec
import org.openstrap.protocol.services.SettingsGroup
import org.openstrap.protocol.toHex
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.security.MessageDigest
import java.util.Locale
import java.util.TimeZone

object HelioFirmware {
    data class Part(val prefix: String, val url: String, val md5: String, val version: String, val length: Long) {
        val type: Int? get() = FirmwareType.BY_PREFIX[prefix]
        fun toMap() = mapOf("part" to prefix, "version" to version, "bytes" to length)
    }

    data class Check(val upToDate: Boolean, val forced: Boolean, val changeLog: String?, val parts: List<Part>) {
        val installOrder: List<Part> get() = parts.filter { it.type != null }.sortedBy { FirmwareType.SINGLE_ORDER.indexOf(it.type) }

        fun toMap() = mapOf(
            "upToDate" to upToDate, "forced" to forced, "changeLog" to changeLog,
            "parts" to installOrder.map { it.toMap() },
        )
    }

    /** What the strap said about itself before the check: firmware, hardware, serial, device information group. */
    @Volatile var identity: Triple<String, String?, String?>? = null
    @Volatile var info: SettingsGroup? = null
    @Volatile var lastCheck: Check? = null

    @Volatile var status = "idle"
        private set
    @Volatile var progress = 0f
        private set
    @Volatile var part = ""
        private set
    @Volatile var error: String? = null
        private set

    fun state(): Map<String, Any?> = mapOf(
        "status" to status, "progress" to progress.toDouble(), "part" to part, "error" to error,
        "check" to lastCheck?.toMap(),
    )

    // ---- The check ----

    private const val DEVICE_SOURCE = 10289411
    private const val PRODUCT_ID = 157
    private val PREFIXES = listOf("firmware", "resource", "baseResource", "extResource", "font", "gps")

    /** Blocking: Zepp's `hasNewVersion` on the first regional host that answers. */
    fun check(session: ZeppSession): Check {
        val (fw, hw, sn) = identity ?: throw IOException("connect the strap first")
        val locale = Locale.getDefault()
        val query = params(fw, hw, sn, session.userId, locale).entries
            .joinToString("&") { (k, v) -> "$k=${URLEncoder.encode(v, "UTF-8")}" }
        var last: Exception? = null
        for (base in ZeppCloud.API_HOSTS) {
            val conn = URL("${base}devices/ALL/hasNewVersion?$query").openConnection() as HttpURLConnection
            conn.connectTimeout = 15_000
            conn.readTimeout = 20_000
            ZeppCloud.headers(locale, session.appToken).forEach { (k, v) -> conn.setRequestProperty(k, v) }
            try {
                val code = conn.responseCode
                val body = (if (code in 200..299) conn.inputStream else conn.errorStream)?.use { it.readBytes().toString(Charsets.UTF_8) }.orEmpty()
                when (code) {
                    in 200..299 -> return parse(body).also { lastCheck = it }
                    401, 403 -> throw IOException("Zepp rejected the sign-in (HTTP $code)")
                    else -> last = IOException("the update server returned HTTP $code")
                }
            } catch (e: IOException) {
                if (e.message?.startsWith("Zepp rejected") == true) throw e
                last = e
            } finally {
                conn.disconnect()
            }
        }
        throw last ?: IOException("couldn't reach the update server")
    }

    private fun params(fw: String, hw: String?, sn: String?, userId: String, locale: Locale): Map<String, String> {
        val g = info?.takeIf { it.group == SettingsCodec.GROUP_DEVICE_INFORMATION }
        val resource = g?.let { SettingsCodec.versionFlag(it[SettingsCodec.KEY_RESOURCE_VERSION]) }
        val font = g?.let { SettingsCodec.versionFlag(it[SettingsCodec.KEY_FONT_VERSION]) }
        val ext = g?.let { SettingsCodec.versionFlag(it[SettingsCodec.KEY_EXT_RESOURCE_VERSION]) }
        val firmwareFlag = g?.get(SettingsCodec.KEY_LANGUAGE_FAMILY)?.number?.toInt() ?: -1
        val p = linkedMapOf(
            "v" to "2.0", "appid" to ZeppCloud.APP_ID,
            "lang" to "${locale.language}_${locale.country}", "country" to locale.country,
            "timezone" to TimeZone.getDefault().id, "channel" to "play",
            "device" to "android_${android.os.Build.VERSION.SDK_INT}", "device_type" to "android_phone",
            "cv" to "${ZeppCloud.APP_VERSION_CODE}_${ZeppCloud.APP_VERSION_NAME}",
            "userid" to userId, "userId" to userId,
            "appVersion" to "${ZeppCloud.APP_VERSION_NAME}_${ZeppCloud.APP_VERSION_CODE}",
            "deviceType" to "ALL", "deviceSource" to "$DEVICE_SOURCE",
            "firmwareVersion" to fw.removePrefix("V").removePrefix("v"),
            "support8Bytes" to "true", "firmwareFlag" to "$firmwareFlag",
            "fontVersion" to "${font?.first ?: 0}", "fontFlag" to "${font?.second ?: 0}",
            "resourceVersion" to "${resource?.first ?: -1}", "resourceFlag" to "${resource?.second ?: -1}",
            // Zepp always sends the base resource as -1/-1 (unstrap codemap 07 §1.4).
            "baseResourceVersion" to "-1", "baseResourceFlag" to "-1",
            "extResourceVersion" to "${ext?.first ?: -1}", "extResourceFlag" to "${ext?.second ?: -1}",
            "vendorId" to "-1", "vendorSource" to "-1",
        )
        sn?.takeIf { it.isNotBlank() }?.let { p["sn"] = it }
        hw?.takeIf { it.isNotBlank() }?.let { p["hardwareVersion"] = it.removePrefix("V").removePrefix("v") }
        p["productionSource"] = "-1"
        p["productId"] = "$PRODUCT_ID"
        return p
    }

    fun parse(body: String): Check {
        val json = runCatching { JSONObject(body) }.getOrElse { throw IOException("unexpected reply from the update server") }
        val parts = PREFIXES.mapNotNull { p ->
            val url = json.optString("${p}Url")
            val md5 = json.optString("${p}Md5")
            val version = json.optString("${p}Version")
            val length = json.optLong("${p}Length", 0)
            val any = url.isNotEmpty() || md5.isNotEmpty() || version.isNotEmpty() || length > 0
            val all = url.isNotEmpty() && md5.isNotEmpty() && version.isNotEmpty() && length > 0
            if (any && !all) throw IOException("the update server sent an incomplete $p entry")
            if (all) Part(p, url, md5, version, length) else null
        }
        val ignore = json.optBoolean("ignore", false)
        return Check(
            upToDate = ignore || parts.isEmpty(),
            forced = json.optInt("upgradeType", 0) == 2,
            changeLog = json.optString("changeLog").takeIf { it.isNotBlank() },
            parts = if (ignore) emptyList() else parts,
        )
    }

    // ---- Download and install ----

    private fun md5(bytes: ByteArray) = MessageDigest.getInstance("MD5").digest(bytes).toHex()

    /** Downloads [p] (or reuses a cached copy) and returns it once its MD5 matches. */
    private fun download(context: Context, p: Part, onProgress: (Float) -> Unit): ByteArray {
        require(p.url.startsWith("https://")) { "refusing a download that isn't HTTPS" }
        val dir = File(context.cacheDir, "helio_firmware").apply { mkdirs() }
        val file = File(dir, p.md5.lowercase())
        if (file.exists()) {
            val cached = file.readBytes()
            if (md5(cached).equals(p.md5, ignoreCase = true)) return cached
        }
        repeat(2) {
            val conn = URL(p.url).openConnection() as HttpURLConnection
            conn.connectTimeout = 30_000
            conn.readTimeout = 30_000
            try {
                if (conn.responseCode !in 200..299) throw IOException("download failed (HTTP ${conn.responseCode})")
                val total = conn.contentLengthLong.takeIf { it > 0 } ?: p.length
                val out = ByteArrayOutputStream()
                conn.inputStream.use { input ->
                    val buf = ByteArray(16 * 1024)
                    while (true) {
                        val n = input.read(buf)
                        if (n < 0) break
                        out.write(buf, 0, n)
                        onProgress(out.size().toFloat() / total)
                    }
                }
                val bytes = out.toByteArray()
                if (md5(bytes).equals(p.md5, ignoreCase = true)) {
                    file.writeBytes(bytes)
                    return bytes
                }
            } finally {
                conn.disconnect()
            }
        }
        throw IOException("the download was damaged twice")
    }

    /** Downloads and installs every part of [lastCheck], firmware first. The strap restarts after each. */
    suspend fun install(context: Context, addr: String, key: String) {
        val check = lastCheck ?: throw HelioException("check for an update first")
        if (status == "downloading" || status == "installing") throw HelioException("an update is already running")
        val wake = context.getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "itsmai:helio-firmware").apply { acquire(45 * 60_000L) }
        error = null
        try {
            for (p in check.installOrder) {
                part = p.prefix
                status = "downloading"
                progress = 0f
                val bytes = kotlinx.coroutines.runInterruptible(kotlinx.coroutines.Dispatchers.IO) {
                    download(context, p) { progress = it }
                }
                status = "installing"
                progress = 0f
                HelioStrap.flash(context, addr, key, bytes, p.type ?: continue) { pr ->
                    progress = when (pr) {
                        is DfuProgress.Transferring -> pr.sent.toFloat() / pr.total
                        else -> 1f
                    }
                    if (pr is DfuProgress.Validating) status = "validating"
                    if (pr is DfuProgress.Applying) status = "applying"
                }
                // The strap restarts to apply the part; give it time before the next one connects.
                kotlinx.coroutines.delay(RESTART_WAIT_MS)
            }
            status = "done"
            lastCheck = null
        } catch (e: Exception) {
            status = "failed"
            error = e.message ?: e.toString()
            throw e
        } finally {
            progress = 0f
            if (wake.isHeld) wake.release()
        }
    }

    private const val RESTART_WAIT_MS = 30_000L
}

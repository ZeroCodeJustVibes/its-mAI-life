// its mAI life: reads the Helio Strap's auth key from the user's own Zepp account. Adapted from unstrap
// (github.com/sayed0am/unstrap, MIT): app/src/main/kotlin/org/openstrap/app/zepp/ZeppCloud.kt and net/Http.kt.
// The user signs in on Zepp's own page; the app token and user id are then read from that site's cookies and the
// account's device list is asked for once. Nothing about the strap or its data is sent.
package life.itsmai.app.helio

import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLDecoder
import java.net.URLEncoder
import java.util.Locale
import java.util.TimeZone
import java.util.UUID

data class ZeppSession(val appToken: String, val userId: String) {
    override fun toString() = "ZeppSession(userId=…, appToken=…)"
}

data class BoundDevice(
    val macAddress: String,
    val authKey: String?,
    val deviceSource: Int,
    val productId: Int?,
    val bindingStatus: Int,
    val activeStatus: Int?,
) {
    val isHelioStrap: Boolean
        get() = deviceSource == DEVICE_SOURCE_GLOBAL || deviceSource == DEVICE_SOURCE_CHINA || productId == PRODUCT_ID

    override fun toString() = "BoundDevice(mac=$macAddress, source=$deviceSource, authKey=${if (authKey == null) "none" else "…"})"

    companion object {
        const val DEVICE_SOURCE_GLOBAL = 10289411
        const val DEVICE_SOURCE_CHINA = 10289410
        const val PRODUCT_ID = 157
    }
}

class ZeppCloudException(message: String, val rejected: Boolean = false) : IOException(message)

object ZeppCloud {
    private const val APP_ID = "428135909242707968"
    private const val APP_NAME = "com.huami.midong"
    private const val APP_VERSION_NAME = "10.10.5-play"
    private const val APP_VERSION_CODE = "151997"

    const val SIGN_IN_URL = "https://user.zepp.com/universalLogin/index.html#/login" +
        "?project_name=watchface" +
        "&project_redirect_uri=https%3A%2F%2Fwatchface.zepp.com%2Fcreate" +
        "&platform_app=com.huami.webapp"
    val COOKIE_URLS = listOf("https://watchface.zepp.com", "https://zepp.com", "https://user.zepp.com", "https://user.huami.com")

    private val API_HOSTS = listOf(
        "https://api-mifit.zepp.com/",
        "https://api-mifit-us2.zepp.com/",
        "https://api-mifit-us3.zepp.com/",
        "https://api-mifit-de2.zepp.com/",
        "https://api-mifit-sg2.zepp.com/",
    )

    /** Sign-in providers that refuse to run in an embedded WebView. */
    val THIRD_PARTY_HOSTS = mapOf(
        "accounts.google.com" to "Google",
        "appleid.apple.com" to "Apple",
        "www.facebook.com" to "Facebook",
        "m.facebook.com" to "Facebook",
        "account.xiaomi.com" to "Xiaomi",
        "access.line.me" to "LINE",
    )

    fun sessionFromCookies(cookies: String?): ZeppSession? {
        if (cookies.isNullOrBlank()) return null
        val map = cookies.split(';').mapNotNull { part ->
            val i = part.indexOf('=')
            if (i <= 0) null else part.substring(0, i).trim() to part.substring(i + 1).trim()
        }.toMap()
        map["hm-user-login-info"]?.let { raw ->
            val json = decodeJson(raw) ?: return@let
            val info = json.optJSONObject("token_info") ?: json
            val token = info.optString("app_token").ifBlank { info.optString("apptoken") }
            val user = info.optString("user_id").ifBlank { info.optString("userid") }
            if (token.isNotBlank() && user.isNotBlank()) return ZeppSession(token, user)
        }
        val token = map["apptoken"]?.let(::urlDecode).orEmpty()
        val user = map["userid"]?.let(::urlDecode).orEmpty()
        return if (token.isNotBlank() && user.isNotBlank()) ZeppSession(token, user) else null
    }

    private fun urlDecode(s: String): String = runCatching { URLDecoder.decode(s, "UTF-8") }.getOrDefault(s)

    private fun decodeJson(raw: String): JSONObject? {
        var s = raw.trim().removeSurrounding("\"")
        repeat(3) {
            runCatching { return JSONObject(s) }
            val next = urlDecode(s)
            if (next == s) return null
            s = next
        }
        return null
    }

    fun parseDeviceList(body: String): List<BoundDevice> {
        val root = runCatching { JSONObject(body) }.getOrElse { throw ZeppCloudException("Unexpected reply from Zepp's device list") }
        val items = root.optJSONArray("items") ?: return emptyList()
        return (0 until items.length()).mapNotNull { i ->
            val item = items.optJSONObject(i) ?: return@mapNotNull null
            val mac = item.optString("macAddress").uppercase()
            if (!MAC.matches(mac)) return@mapNotNull null
            val extra = item.optJSONObject("additionalInfo")
                ?: item.optString("additionalInfo").takeIf { it.isNotBlank() }?.let { runCatching { JSONObject(it) }.getOrNull() }
                ?: JSONObject()
            BoundDevice(
                macAddress = mac,
                authKey = normalizeKey(extra.optString("auth_key")),
                deviceSource = item.optInt("deviceSource"),
                productId = extra.optInt("productId", -1).takeIf { it >= 0 },
                bindingStatus = item.optInt("bindingStatus"),
                activeStatus = if (item.has("activeStatus")) item.optInt("activeStatus") else null,
            )
        }
    }

    /** A bound strap with a usable key first, then the most recently active one. */
    fun pickHelioStrap(devices: List<BoundDevice>): BoundDevice? =
        devices.filter { it.isHelioStrap }
            .sortedWith(
                compareByDescending<BoundDevice> { it.authKey != null }
                    .thenByDescending { it.bindingStatus == 1 }.thenByDescending { it.activeStatus == 1 },
            )
            .firstOrNull()

    fun normalizeKey(raw: String?): String? {
        val hex = raw.orEmpty().trim().removePrefix("0x").removePrefix("0X").filter { it.isLetterOrDigit() }.lowercase()
        return hex.takeIf { it.length == 32 && it.all { c -> c in '0'..'9' || c in 'a'..'f' } }
    }

    private val MAC = Regex("^([0-9A-F]{2}:){5}[0-9A-F]{2}$")

    /** Blocking: tries the regional hosts until one lists a device. */
    fun listDevices(session: ZeppSession): List<BoundDevice> {
        var lastError: Exception? = null
        var empty: List<BoundDevice>? = null
        for (base in API_HOSTS) {
            try {
                val devices = parseDeviceList(get(base, session))
                if (devices.isNotEmpty()) return devices
                if (empty == null) empty = devices
            } catch (e: ZeppCloudException) {
                lastError = e
                if (e.rejected) break
            } catch (e: IOException) {
                lastError = e
            }
        }
        return empty ?: throw (lastError ?: ZeppCloudException("Couldn't reach Zepp's servers"))
    }

    private fun get(base: String, session: ZeppSession): String {
        val locale = Locale.getDefault()
        val params = linkedMapOf(
            "enableMultiDeviceOnMultiType" to "true",
            "enableMultiDevice" to "true",
            "userid" to session.userId,
            "appid" to APP_ID,
            "channel" to "play",
            "device" to "android_${android.os.Build.VERSION.SDK_INT}",
            "device_type" to "android_phone",
            "cv" to "${APP_VERSION_CODE}_$APP_VERSION_NAME",
            "v" to "2.0",
            "lang" to "${locale.language}_${locale.country}",
            "country" to locale.country,
            "timezone" to TimeZone.getDefault().id,
        )
        val query = params.entries.joinToString("&") { (k, v) -> "$k=${URLEncoder.encode(v, "UTF-8")}" }
        val user = URLEncoder.encode(session.userId, "UTF-8")
        val conn = URL("${base}users/$user/devices?$query").openConnection() as HttpURLConnection
        conn.connectTimeout = 15_000
        conn.readTimeout = 20_000
        headers(locale, session.appToken).forEach { (k, v) -> conn.setRequestProperty(k, v) }
        try {
            val code = conn.responseCode
            val body = (if (code in 200..299) conn.inputStream else conn.errorStream)?.use { input ->
                val out = ByteArrayOutputStream()
                val buf = ByteArray(16 * 1024)
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    out.write(buf, 0, n)
                    if (out.size() > 4 * 1024 * 1024) throw IOException("reply too large")
                }
                String(out.toByteArray(), Charsets.UTF_8)
            }.orEmpty()
            return when (code) {
                in 200..299 -> body
                401, 403 -> throw ZeppCloudException("Zepp rejected the sign-in (HTTP $code)", rejected = true)
                else -> throw ZeppCloudException("Zepp's device list returned HTTP $code")
            }
        } finally {
            conn.disconnect()
        }
    }

    private fun headers(locale: Locale, appToken: String): Map<String, String> = linkedMapOf(
        "apptoken" to appToken,
        "appname" to APP_NAME,
        "appplatform" to "android_phone",
        "channel" to "play",
        "cv" to "${APP_VERSION_CODE}_$APP_VERSION_NAME",
        "v" to "2.0",
        "lang" to "${locale.language}_${locale.country}",
        "country" to locale.country,
        "timezone" to TimeZone.getDefault().id,
        "hm-privacy-diagnostics" to "false",
        "hm-privacy-ceip" to "false",
        "X-Request-Id" to UUID.randomUUID().toString(),
    )
}

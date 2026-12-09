// its mAI life: the Zepp sign-in for the Helio Strap's key. The user signs in on Zepp's own page in a WebView (the
// app never sees the password); the app token is read from that site's cookies, the device list is asked for once,
// and the strap's address and key go back to Flutter. The cookies are cleared again right after.
// Follows unstrap's ZeppSignIn (github.com/sayed0am/unstrap, MIT).
// SPDX-License-Identifier: GPL-3.0-only
package life.itsmai.app.helio

import android.annotation.SuppressLint
import android.app.Activity
import android.graphics.Color
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.WebResourceRequest
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView

class ZeppSignInActivity : Activity() {
    private val main = Handler(Looper.getMainLooper())
    private var web: WebView? = null
    private var done = false
    private lateinit var note: TextView
    private lateinit var spinner: ProgressBar

    private val poll = object : Runnable {
        override fun run() {
            if (done) return
            val session = ZeppCloud.sessionFromCookies(cookies())
            if (session != null) fetch(session) else main.postDelayed(this, POLL_MS)
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val dark = (resources.configuration.uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK) ==
            android.content.res.Configuration.UI_MODE_NIGHT_YES
        val fg = if (dark) Color.WHITE else Color.BLACK
        val pad = (16 * resources.displayMetrics.density).toInt()
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(if (dark) Color.BLACK else Color.WHITE)
            fitsSystemWindows = true
        }
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(pad, pad / 2, pad / 2, pad / 2)
        }
        bar.addView(
            TextView(this).apply {
                text = intent.getStringExtra(EXTRA_TITLE) ?: "Zepp"
                textSize = 20f
                setTextColor(fg)
            },
            LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f),
        )
        bar.addView(Button(this).apply {
            text = intent.getStringExtra(EXTRA_CLOSE) ?: "×"
            setOnClickListener { finishWith(null) }
        })
        root.addView(bar)
        note = TextView(this).apply {
            text = intent.getStringExtra(EXTRA_NOTE).orEmpty()
            setTextColor(fg)
            setPadding(pad, 0, pad, pad / 2)
        }
        root.addView(note)
        spinner = ProgressBar(this).apply { visibility = android.view.View.GONE }
        root.addView(spinner)
        val view = WebView(this).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.setSupportMultipleWindows(false)
            CookieManager.getInstance().setAcceptCookie(true)
            CookieManager.getInstance().setAcceptThirdPartyCookies(this, true)
            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                    ZeppCloud.THIRD_PARTY_HOSTS[request.url.host]?.let { thirdParty(it); return true }
                    return request.url.scheme != "https"
                }

                override fun onPageStarted(view: WebView, url: String?, favicon: android.graphics.Bitmap?) {
                    ZeppCloud.THIRD_PARTY_HOSTS[url?.let(android.net.Uri::parse)?.host]?.let { view.stopLoading(); thirdParty(it) }
                }
            }
        }
        web = view
        root.addView(view, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
        setContentView(root)
        clearCookies()
        view.loadUrl(ZeppCloud.SIGN_IN_URL)
        main.postDelayed(poll, POLL_MS)
    }

    private fun thirdParty(provider: String) {
        note.text = (intent.getStringExtra(EXTRA_THIRD_PARTY) ?: "%s").replace("%s", provider)
    }

    private fun fetch(session: ZeppSession) {
        web?.visibility = android.view.View.GONE
        spinner.visibility = android.view.View.VISIBLE
        note.text = intent.getStringExtra(EXTRA_FETCHING).orEmpty()
        Thread {
            val result: Map<String, Any?> = if (intent.getStringExtra(EXTRA_PURPOSE) == PURPOSE_FIRMWARE) {
                try {
                    HelioFirmware.check(session).toMap()
                } catch (e: Exception) {
                    HelioStrap.log("zepp: firmware check failed: $e")
                    mapOf("error" to (e.message ?: "failed"))
                }
            } else try {
                val devices = ZeppCloud.listDevices(session)
                val strap = ZeppCloud.pickHelioStrap(devices)
                HelioStrap.log("zepp: ${devices.size} devices, strap ${strap?.macAddress ?: "none"}")
                when {
                    strap == null -> mapOf("error" to "noStrap")
                    strap.authKey == null -> mapOf("error" to "noKey", "address" to strap.macAddress)
                    else -> mapOf("address" to strap.macAddress, "key" to strap.authKey)
                }
            } catch (e: Exception) {
                HelioStrap.log("zepp: device list failed: $e")
                mapOf("error" to (e.message ?: "failed"))
            }
            main.post { finishWith(result) }
        }.start()
    }

    private fun finishWith(result: Map<String, Any?>?) {
        if (done) return
        done = true
        clearCookies()
        signInResult?.invoke(result)
        signInResult = null
        finish()
    }

    override fun onDestroy() {
        main.removeCallbacks(poll)
        web?.destroy()
        web = null
        if (!done) {
            done = true
            signInResult?.invoke(null)
            signInResult = null
        }
        super.onDestroy()
    }

    private fun cookies(): String {
        val cm = CookieManager.getInstance()
        return ZeppCloud.COOKIE_URLS.mapNotNull { cm.getCookie(it) }.joinToString("; ")
    }

    private fun clearCookies() {
        CookieManager.getInstance().removeAllCookies(null)
        CookieManager.getInstance().flush()
        WebStorage.getInstance().deleteAllData()
    }

    companion object {
        const val EXTRA_TITLE = "title"
        const val EXTRA_NOTE = "note"
        const val EXTRA_CLOSE = "close"
        const val EXTRA_FETCHING = "fetching"
        const val EXTRA_THIRD_PARTY = "thirdParty"
        const val EXTRA_PURPOSE = "purpose"
        const val PURPOSE_FIRMWARE = "firmware"
        private const val POLL_MS = 1_000L

        /** Where the result goes; set by the bridge before it starts the activity. */
        var signInResult: ((Map<String, Any?>?) -> Unit)? = null
    }
}

// its mAI life: the Helio Strap, driven from Dart.
// SPDX-License-Identifier: GPL-3.0-only
package life.itsmai.app.helio

import android.app.Activity
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

object HelioBridge {
    const val CHANNEL = "itsmai/helio"
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val main = Handler(Looper.getMainLooper())

    fun attach(activity: Activity, channel: MethodChannel) {
        val context = activity.applicationContext
        channel.setMethodCallHandler { call, result ->
            val address = call.argument<String>("address")
            val key = call.argument<String>("key")
            // Kept natively too (no-backup folder), so buzzes and the background link work without Flutter.
            if (address != null && key != null && address.isNotEmpty() && key.isNotEmpty()) HelioLink.setCreds(context, address, key)
            when (call.method) {
                "state" -> result.success(HelioStrap.state())
                "log" -> result.success(HelioStrap.logText())
                "commit" -> {
                    HelioStrap.commit()
                    result.success(true)
                }
                "forget" -> {
                    if (address != null) HelioStrap.forget(context, address)
                    HelioLink.clearCreds(context)
                    HelioService.stop(context)
                    run(result) { HelioStrap.disconnect(); true }
                }
                "queued" -> result.success(HelioQueue.list(context))
                "restStress" -> {
                    HelioRestStress.configure(context, call.arguments as? Map<*, *> ?: emptyMap<String, Any>())
                    result.success(true)
                }
                "influx" -> {
                    HelioInflux.configure(context, call.arguments as? Map<*, *> ?: emptyMap<String, Any>())
                    result.success(true)
                }
                "dropQueued" -> {
                    HelioQueue.drop(context, call.argument<List<String>>("names").orEmpty())
                    result.success(true)
                }
                "rereadNights" -> {
                    if (address != null) HelioStrap.rereadNights(context, address)
                    result.success(address != null)
                }
                "disconnect" -> run(result) { HelioStrap.disconnect(); true }
                "signIn" -> signIn(activity, call, result)
                "link" -> result.success(HelioLink.settings(context))
                "setLink" -> {
                    val changed = HelioLink.update(context, call.arguments as? Map<*, *> ?: emptyMap<String, Any>())
                    if ("stay" in changed) {
                        if (HelioLink.bool(context, "stay")) HelioService.startIfWanted(context) else HelioService.stop(context)
                    }
                    if ("wearReminder" in changed) {
                        if (HelioLink.bool(context, "wearReminder")) scope.launch { runCatching { HelioStrap.enableWearAlert(context) } }
                        else HelioLink.wear(context, null)
                    }
                    result.success(HelioLink.settings(context))
                }
                "firmware" -> result.success(HelioFirmware.state())
                "firmwareCheck" -> {
                    if (address == null || key == null) return@setMethodCallHandler result.error("args", "address and key", null)
                    // The strap first says what it runs; then Zepp's sign-in asks the update server.
                    scope.launch {
                        val ok = runCatching { HelioStrap.identify(context, address, key) }
                        main.post {
                            ok.fold(
                                onSuccess = { signIn(activity, call, result) },
                                onFailure = { result.error("helio", it.message ?: it.toString(), null) },
                            )
                        }
                    }
                }
                "firmwareInstall" -> {
                    if (address == null || key == null) return@setMethodCallHandler result.error("args", "address and key", null)
                    scope.launch { runCatching { HelioFirmware.install(context, address, key) } }
                    result.success(true)
                }
                "openAccess" -> {
                    val ok = runCatching {
                        activity.startActivity(Intent(android.provider.Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                    }.isSuccess
                    result.success(ok)
                }
                "testBuzz" -> run(result) {
                    val pattern = HelioLink.PATTERNS[call.argument<String>("pattern")] ?: HelioLink.pattern(context)
                    HelioStrap.buzz(context, pattern)
                    true
                }
                else -> {
                    if (address == null || key == null) return@setMethodCallHandler result.error("args", "address and key", null)
                    run(result) { strapCall(context, call, address, key) }
                }
            }
        }
    }

    private suspend fun strapCall(context: android.content.Context, call: MethodCall, address: String, key: String): Any? =
        when (call.method) {
            "connect" -> HelioStrap.connect(context, address, key)
            "sync" -> HelioStrap.sync(context, address, key)
            "find" -> HelioStrap.find(context, address, key, call.argument<Boolean>("on") != false)
            "restart" -> HelioStrap.restart(context, address, key)
            "health" -> HelioStrap.healthSettings(context, address, key)
            "setHealth" -> HelioStrap.setHealth(
                context, address, key, call.argument<Int>("setting") ?: 0, call.argument<Int>("value") ?: 0,
            )
            "profile" -> HelioStrap.setProfile(
                context, address, key, call.argument<Int>("birthYear"), call.argument<String>("gender"),
                call.argument<Int>("heightCm"), call.argument<Double>("weightKg"),
            )
            "steps" -> HelioStrap.steps(context, address, key)
            "alarms" -> HelioStrap.alarms(context, address, key)
            "saveAlarm" -> HelioStrap.saveAlarm(
                context, address, key, call.argument<Map<*, *>>("alarm") ?: emptyMap<String, Any>(), call.argument<Boolean>("isNew") == true,
            )
            "deleteAlarm" -> HelioStrap.deleteAlarm(context, address, key, call.argument<Int>("index") ?: 0)
            "live" -> {
                HelioStrap.live(context, address, key, call.argument<Boolean>("on") == true)
                true
            }
            else -> throw NotImplementedError(call.method)
        }

    private fun run(result: MethodChannel.Result, work: suspend () -> Any?) {
        scope.launch {
            val out = runCatching { work() }
            main.post {
                out.fold(
                    onSuccess = { result.success(it) },
                    onFailure = {
                        if (it is NotImplementedError) result.notImplemented()
                        else result.error("helio", it.message ?: it.toString(), null)
                    },
                )
            }
        }
    }

    private fun signIn(activity: Activity, call: MethodCall, result: MethodChannel.Result) {
        ZeppSignInActivity.signInResult?.invoke(null)
        ZeppSignInActivity.signInResult = { out -> main.post { result.success(out) } }
        val intent = Intent(activity, ZeppSignInActivity::class.java)
        for (k in listOf(
            ZeppSignInActivity.EXTRA_TITLE, ZeppSignInActivity.EXTRA_NOTE, ZeppSignInActivity.EXTRA_CLOSE,
            ZeppSignInActivity.EXTRA_FETCHING, ZeppSignInActivity.EXTRA_THIRD_PARTY, ZeppSignInActivity.EXTRA_PURPOSE,
        )) {
            call.argument<String>(k)?.let { intent.putExtra(k, it) }
        }
        try {
            activity.startActivity(intent)
        } catch (e: Exception) {
            ZeppSignInActivity.signInResult = null
            result.success(mapOf("error" to (e.message ?: "failed")))
        }
    }
}

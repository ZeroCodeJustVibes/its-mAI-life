// its mAI life: screen time from Android's usage stats, and a rough
// location for the weather on Today.
// SPDX-License-Identifier: GPL-3.0-only
package life.itsmai.app

import android.Manifest
import android.app.Activity
import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.provider.Settings
import io.flutter.plugin.common.MethodChannel

object LifeBridge {
    const val CHANNEL = "itsmai/life"
    private const val REQUEST_CODE = 4273
    private var pending: MethodChannel.Result? = null
    private var pendingActivity: Activity? = null

    fun attach(activity: Activity, channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "screenAccess" -> result.success(hasUsageAccess(activity))
                "openScreenAccess" -> result.success(openUsageAccess(activity))
                "screenTime" -> {
                    val start = (call.argument<Number>("start") ?: 0).toLong()
                    val end = (call.argument<Number>("end") ?: 0).toLong()
                    if (!hasUsageAccess(activity)) return@setMethodCallHandler result.success(null)
                    Thread {
                        val out = try { screenTime(activity, start, end) } catch (e: Exception) { null }
                        activity.runOnUiThread { result.success(out) }
                    }.start()
                }
                "location" -> location(activity, result)
                else -> result.notImplemented()
            }
        }
    }

    private fun hasUsageAccess(context: Context): Boolean {
        val ops = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ops.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName)
        } else {
            @Suppress("DEPRECATION")
            ops.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName)
        }
        return mode == AppOpsManager.MODE_ALLOWED
    }

    private fun openUsageAccess(activity: Activity): Boolean = try {
        activity.startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
        true
    } catch (e: Exception) {
        false
    }

    /// Foreground time per app between start and end, counted from resume
    /// and pause events as Digital Wellbeing does. The home screen and this
    /// app's own time do not count. Also how often the phone was unlocked.
    private fun screenTime(context: Context, start: Long, end: Long): Map<String, Any?> {
        val manager = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        val pm = context.packageManager
        val home = pm.resolveActivity(
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME), 0,
        )?.activityInfo?.packageName
        val skip = setOfNotNull(home, context.packageName, "com.android.systemui")
        val events = manager.queryEvents(start, end)
        val event = UsageEvents.Event()
        val since = HashMap<String, Long>()
        val total = HashMap<String, Long>()
        var unlocks = 0
        while (events.hasNextEvent()) {
            events.getNextEvent(event)
            val pkg = event.packageName ?: continue
            when (event.eventType) {
                UsageEvents.Event.ACTIVITY_RESUMED -> since[pkg] = event.timeStamp
                UsageEvents.Event.ACTIVITY_PAUSED, UsageEvents.Event.ACTIVITY_STOPPED -> {
                    val from = since.remove(pkg) ?: continue
                    total[pkg] = (total[pkg] ?: 0L) + (event.timeStamp - from)
                }
                UsageEvents.Event.SCREEN_NON_INTERACTIVE -> {
                    for ((p, from) in since) total[p] = (total[p] ?: 0L) + (event.timeStamp - from)
                    since.clear()
                }
                UsageEvents.Event.KEYGUARD_HIDDEN -> unlocks++
            }
        }
        val now = minOf(end, System.currentTimeMillis())
        for ((p, from) in since) total[p] = (total[p] ?: 0L) + (now - from)
        val apps = total.filterKeys { it !in skip }.filterValues { it > 0 }
        val top = apps.entries.sortedByDescending { it.value }.take(5).map { (pkg, ms) ->
            val label = try {
                pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString()
            } catch (e: Exception) {
                pkg.substringAfterLast('.')
            }
            mapOf("package" to pkg, "label" to label, "ms" to ms)
        }
        return mapOf("ms" to apps.values.sum(), "unlocks" to unlocks, "apps" to top)
    }

    /// A rough position: the last one the phone knows, else one fresh fix.
    private fun location(activity: Activity, result: MethodChannel.Result) {
        if (activity.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            pending?.success(null)
            pending = result
            pendingActivity = activity
            try {
                activity.requestPermissions(arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION), REQUEST_CODE)
            } catch (e: Exception) {
                pending = null
                result.success(null)
            }
            return
        }
        read(activity, result)
    }

    private fun read(activity: Activity, result: MethodChannel.Result) {
        val manager = activity.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        fun send(l: Location?) = result.success(
            l?.let { mapOf("lat" to it.latitude, "lon" to it.longitude) },
        )
        try {
            val last = listOf(
                LocationManager.NETWORK_PROVIDER,
                LocationManager.PASSIVE_PROVIDER,
                LocationManager.GPS_PROVIDER,
            ).mapNotNull { p ->
                try { manager.getLastKnownLocation(p) } catch (e: SecurityException) { null }
            }.maxByOrNull { it.time }
            if (last != null) return send(last)
            val provider = LocationManager.NETWORK_PROVIDER
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && manager.isProviderEnabled(provider)) {
                var done = false
                val handler = Handler(Looper.getMainLooper())
                manager.getCurrentLocation(provider, null, activity.mainExecutor) { l ->
                    if (!done) { done = true; send(l) }
                }
                handler.postDelayed({ if (!done) { done = true; send(null) } }, 10000)
                return
            }
            send(null)
        } catch (e: Exception) {
            send(null)
        }
    }

    fun onPermissionResult(requestCode: Int, results: IntArray): Boolean {
        if (requestCode != REQUEST_CODE) return false
        val result = pending ?: return true
        val activity = pendingActivity
        pending = null
        pendingActivity = null
        if (activity != null && results.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            read(activity, result)
        } else {
            result.success(null)
        }
        return true
    }
}

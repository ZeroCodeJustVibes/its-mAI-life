// its mAI life: starts, stops and reads the workout recording.
// SPDX-License-Identifier: GPL-3.0-only
package life.itsmai.app

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.SystemClock
import io.flutter.plugin.common.MethodChannel

object WorkoutBridge {
    const val CHANNEL = "itsmai/workout"
    private const val REQUEST_CODE = 4272
    private var pending: MethodChannel.Result? = null

    fun attach(activity: Activity, channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "permissions" -> permissions(
                    activity,
                    call.argument<Boolean>("gps") == true,
                    call.argument<Boolean>("steps") == true,
                    result,
                )
                "start" -> {
                    WorkoutAlerts.stop()
                    WorkoutService.reset()
                    RunCoach.configure(call.argument<List<Int>>("coach"))
                    val intent = Intent(activity, WorkoutService::class.java)
                        .putExtra(WorkoutService.EXTRA_TITLE, call.argument<String>("title") ?: "Workout")
                        .putExtra(WorkoutService.EXTRA_GPS, call.argument<Boolean>("gps") == true)
                        .putExtra(WorkoutService.EXTRA_STEPS, call.argument<Boolean>("steps") == true)
                        .putExtra(WorkoutService.EXTRA_SENSOR, call.argument<String>("sensor"))
                        .putExtra(WorkoutService.EXTRA_HELIO_ADDRESS, call.argument<String>("helioAddress"))
                        .putExtra(WorkoutService.EXTRA_HELIO_KEY, call.argument<String>("helioKey"))
                        .putExtra(WorkoutService.EXTRA_HELIO_SPORT, call.argument<Int>("helioSport") ?: 0)
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            activity.startForegroundService(intent)
                        } else {
                            activity.startService(intent)
                        }
                        RunCoach.start(activity.applicationContext)
                        result.success(true)
                    } catch (e: Exception) {
                        WorkoutService.running = false
                        result.success(false)
                    }
                }
                "alerts" -> {
                    @Suppress("UNCHECKED_CAST")
                    val map = (call.arguments as? Map<String, Any?>)?.mapNotNull { (k, v) -> (v as? Number)?.let { k to it.toInt() } }?.toMap()
                    WorkoutAlerts.configure(activity.applicationContext, map)
                    result.success(true)
                }
                "pause" -> {
                    WorkoutService.pause(activity.applicationContext)
                    result.success(state())
                }
                "resume" -> {
                    WorkoutService.resume(activity.applicationContext)
                    result.success(state())
                }
                "stop" -> {
                    val seconds = WorkoutService.activeMs() / 1000
                    WorkoutService.closePause()
                    val state = state() + mapOf(
                        "seconds" to seconds,
                        "pauses" to WorkoutService.pauseArray(),
                        "sensorSeries" to HrSensor.Recording.result(),
                        "track" to WorkoutService.trackArray(),
                        "baro" to WorkoutService.baroArray(),
                        "stepLog" to WorkoutService.stepArray(),
                    )
                    RunCoach.stop()
                    RunCoach.configure(null)
                    WorkoutAlerts.stop()
                    HrSensor.Recording.stop()
                    HrSensor.release()
                    try {
                        activity.startService(
                            Intent(activity, WorkoutService::class.java).setAction(WorkoutService.ACTION_STOP),
                        )
                    } catch (_: Exception) {}
                    WorkoutService.running = false
                    result.success(state)
                }
                "state" -> result.success(state())
                else -> result.notImplemented()
            }
        }
    }

    private fun state(): Map<String, Any?> = mapOf(
        "running" to WorkoutService.running,
        "paused" to WorkoutService.paused,
        "start" to WorkoutService.startedWall,
        "seconds" to WorkoutService.activeMs() / 1000,
        "meters" to WorkoutService.meters,
        "elevation" to WorkoutService.elevation,
        "steps" to WorkoutService.steps,
        "accuracy" to WorkoutService.accuracy,
        "fix" to WorkoutService.fix,
        "gps" to WorkoutService.useGps,
        "points" to synchronized(WorkoutService.points) { WorkoutService.points.size },
        "sensor" to if (HrSensor.address != null) HrSensor.state() else life.itsmai.app.helio.HelioStrap.recordingSensor(),
    )

    private fun permissions(activity: Activity, gps: Boolean, steps: Boolean, result: MethodChannel.Result) {
        val wanted = buildList {
            if (gps) {
                add(Manifest.permission.ACCESS_FINE_LOCATION)
                add(Manifest.permission.ACCESS_COARSE_LOCATION)
            }
            if (steps && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                add(Manifest.permission.ACTIVITY_RECOGNITION)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                add(Manifest.permission.POST_NOTIFICATIONS)
            }
        }
        val missing = wanted.filter {
            activity.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED
        }
        if (missing.isEmpty()) return result.success(true)
        pending?.success(false)
        pending = result
        try {
            activity.requestPermissions(missing.toTypedArray(), REQUEST_CODE)
        } catch (e: Exception) {
            pending = null
            result.success(false)
        }
    }

    fun onPermissionResult(requestCode: Int, permissions: Array<out String>, results: IntArray): Boolean {
        if (requestCode != REQUEST_CODE) return false
        val result = pending ?: return true
        pending = null
        // Location is what matters; notifications and steps are optional.
        val granted = permissions.indices.all { i ->
            results.getOrNull(i) == PackageManager.PERMISSION_GRANTED ||
                permissions[i] != Manifest.permission.ACCESS_FINE_LOCATION
        }
        result.success(granted)
        return true
    }
}

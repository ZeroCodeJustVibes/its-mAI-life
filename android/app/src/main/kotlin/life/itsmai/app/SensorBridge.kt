// its mAI life: finding, pairing and testing a Bluetooth heart rate sensor.
// SPDX-License-Identifier: GPL-3.0-only
package life.itsmai.app

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.provider.Settings
import io.flutter.plugin.common.MethodChannel

object SensorBridge {
    const val CHANNEL = "itsmai/sensor"
    private const val REQUEST_CODE = 4273
    private var pending: MethodChannel.Result? = null

    fun attach(activity: Activity, channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            val context = activity.applicationContext
            when (call.method) {
                "permissions" -> permissions(activity, result)
                "enabled" -> result.success(HrSensor.enabled(context))
                "openBluetooth" -> {
                    try {
                        activity.startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "scanStart" -> result.success(HrSensor.startScan(context))
                "scanStop" -> {
                    HrSensor.stopScan(context)
                    result.success(true)
                }
                "scanResults" -> result.success(HrSensor.results())
                "connect" -> {
                    val address = call.argument<String>("address")
                    if (address == null || !HrSensor.allowed(context)) {
                        result.success(false)
                    } else {
                        HrSensor.connect(context, address)
                        result.success(true)
                    }
                }
                "disconnect" -> {
                    // A running recording keeps its sensor.
                    if (!HrSensor.Recording.active) HrSensor.disconnect()
                    result.success(true)
                }
                "state" -> result.success(HrSensor.state())
                else -> result.notImplemented()
            }
        }
    }

    private fun permissions(activity: Activity, result: MethodChannel.Result) {
        val missing = HrSensor.permissions().filter {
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

    fun onPermissionResult(requestCode: Int, results: IntArray): Boolean {
        if (requestCode != REQUEST_CODE) return false
        val result = pending ?: return true
        pending = null
        result.success(results.isNotEmpty() && results.all { it == PackageManager.PERMISSION_GRANTED })
        return true
    }
}

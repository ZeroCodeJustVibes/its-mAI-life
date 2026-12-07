// its mAI life: all-day heart rate from a Bluetooth strap or band that
// speaks the standard heart rate profile. Keeps the sensor connected in the
// background, sums each minute up (mean, lowest, highest, HRV) and writes
// the minutes to a file the app takes in when it opens.
// SPDX-License-Identifier: GPL-3.0-only
package life.itsmai.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat
import java.io.File
import kotlin.math.abs
import kotlin.math.sqrt

/// Per-minute sums of the beats the sensor sends while monitoring.
object Monitor {
    @Volatile var active = false
    @Volatile var lastBpm = 0
    @Volatile var minutesToday = 0
    private var minute = -1L
    private var sum = 0L
    private var count = 0
    private var low = Int.MAX_VALUE
    private var high = 0
    private val rr = ArrayList<Int>()
    private var file: File? = null

    fun init(context: Context) {
        if (file == null) file = File(context.filesDir, "monitor_minutes.csv")
    }

    fun heart(bpm: Int, beats: List<Int>) = synchronized(this) {
        if (!active || bpm <= 0) return
        val now = System.currentTimeMillis() / 60000L
        if (now != minute) flush(now)
        sum += bpm
        count++
        if (bpm < low) low = bpm
        if (bpm > high) high = bpm
        rr.addAll(beats)
        lastBpm = bpm
    }

    /// Writes the minute that ended, if it had beats, and starts [next].
    private fun flush(next: Long) {
        if (minute >= 0 && count > 0) {
            val hrv = rmssd(rr)
            val line = "$minute,${sum.toDouble() / count},$low,$high,${hrv ?: ""}\n"
            try { file?.appendText(line) } catch (_: Exception) {}
            minutesToday++
        }
        minute = next
        sum = 0
        count = 0
        low = Int.MAX_VALUE
        high = 0
        rr.clear()
    }

    fun close() = synchronized(this) { flush(-1) }

    /// The minutes written so far, as [epoch minute, mean, low, high, rmssd
    /// or -1]; the file is emptied.
    fun take(context: Context): List<List<Number>> = synchronized(this) {
        init(context)
        val f = file ?: return emptyList()
        if (!f.exists()) return emptyList()
        val out = try {
            f.readLines().mapNotNull { line ->
                val p = line.split(',')
                if (p.size < 4) return@mapNotNull null
                try {
                    listOf<Number>(
                        p[0].toLong(),
                        p[1].toDouble(),
                        p[2].toInt(),
                        p[3].toInt(),
                        p.getOrNull(4)?.toDoubleOrNull() ?: -1.0,
                    )
                } catch (_: NumberFormatException) {
                    null
                }
            }
        } catch (_: Exception) {
            emptyList()
        }
        try { f.writeText("") } catch (_: Exception) {}
        out
    }

    private fun rmssd(rr: List<Int>): Double? {
        if (rr.size < 10) return null
        var s = 0.0
        var n = 0
        for (k in 1 until rr.size) {
            val a = rr[k - 1]
            val b = rr[k]
            if (a !in 300..2000 || b !in 300..2000 || abs(b - a) > a * 0.25) continue
            s += (b - a).toDouble() * (b - a)
            n++
        }
        return if (n < 5) null else sqrt(s / n)
    }
}

class MonitorService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private val tick = object : Runnable {
        override fun run() {
            if (!Monitor.active) return
            post()
            handler.postDelayed(this, 60_000L)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stop()
            return START_NOT_STICKY
        }
        val prefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        // Restarted by the system after the process was killed: no extras.
        val address = intent?.getStringExtra(EXTRA_ADDRESS) ?: prefs.getString(KEY_ADDRESS, null)
        if (address == null || !HrSensor.allowed(this)) {
            stopSelf()
            return START_NOT_STICKY
        }
        prefs.edit().putString(KEY_ADDRESS, address).apply()
        ensureChannel()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(NOTIFICATION_ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
            } else {
                startForeground(NOTIFICATION_ID, notification())
            }
        } catch (e: Exception) {
            stopSelf()
            return START_NOT_STICKY
        }
        Monitor.init(this)
        Monitor.active = true
        running = true
        HrSensor.connect(applicationContext, address)
        handler.removeCallbacks(tick)
        handler.postDelayed(tick, 60_000L)
        return START_STICKY
    }

    private fun stop() {
        Monitor.close()
        Monitor.active = false
        running = false
        handler.removeCallbacks(tick)
        getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().remove(KEY_ADDRESS).apply()
        HrSensor.release()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        handler.removeCallbacks(tick)
        Monitor.close()
        super.onDestroy()
    }

    private fun notification() = NotificationCompat.Builder(this, CHANNEL_ID)
        .setSmallIcon(R.drawable.ic_stat_notify)
        .setContentTitle(title)
        .setContentText(
            when {
                !HrSensor.connected -> waiting
                HrSensor.hr > 0 -> "♥ ${HrSensor.hr} bpm · ${HrSensor.name}"
                else -> HrSensor.name
            },
        )
        .setOngoing(true)
        .setSilent(true)
        .setContentIntent(
            packageManager.getLaunchIntentForPackage(packageName)?.let {
                PendingIntent.getActivity(this, 0, it, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            },
        )
        .build()

    private fun post() {
        try {
            getSystemService(NotificationManager::class.java)?.notify(NOTIFICATION_ID, notification())
        } catch (_: Exception) {}
    }

    private fun ensureChannel() {
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(CHANNEL_ID, title, NotificationManager.IMPORTANCE_MIN)
        channel.setShowBadge(false)
        channel.setSound(null, null)
        manager.createNotificationChannel(channel)
    }

    companion object {
        private const val CHANNEL_ID = "wearable_monitor"
        private const val NOTIFICATION_ID = 7343
        private const val PREFS = "itsmai_monitor"
        private const val KEY_ADDRESS = "address"
        const val ACTION_STOP = "life.itsmai.app.monitor.STOP"
        const val EXTRA_ADDRESS = "address"

        @Volatile var running = false
        // Set from the app in its language.
        @Volatile var title = "Heart rate monitoring"
        @Volatile var waiting = "Waiting for the sensor"
    }
}

// its mAI life: keeps a workout recording alive with the screen off.
// SPDX-License-Identifier: GPL-3.0-only
package life.itsmai.app

import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import androidx.core.app.NotificationCompat

/// Distance from GPS and steps from the phone's step counter while a
/// workout is recorded. The numbers live here, so they keep counting while
/// the app is in the background; the app reads them with WorkoutBridge.
class WorkoutService : Service(), LocationListener, SensorEventListener {

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            finish()
            return START_NOT_STICKY
        }
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: "Workout"
        Companion.title = title
        useGps = intent?.getBooleanExtra(EXTRA_GPS, false) == true && hasLocation()
        useSteps = intent?.getBooleanExtra(EXTRA_STEPS, false) == true
        val sensor = intent?.getStringExtra(EXTRA_SENSOR)
        useSensor = sensor != null && HrSensor.allowed(this)
        val helioAddress = intent?.getStringExtra(EXTRA_HELIO_ADDRESS)
        val helioKey = intent?.getStringExtra(EXTRA_HELIO_KEY)
        val useHelio = !useSensor && helioAddress != null && helioKey != null && HrSensor.allowed(this)
        ensureChannel()
        val open = packageManager.getLaunchIntentForPackage(packageName)?.let {
            PendingIntent.getActivity(this, 0, it, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        }
        contentIntent = open
        val notification = buildNotification(this)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                var type = if (useGps) ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
                else ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
                if (useSensor || useHelio) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
                startForeground(NOTIFICATION_ID, notification, type)
            } else if (useGps && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (e: Exception) {
            useGps = false
            try { startForeground(NOTIFICATION_ID, notification) } catch (_: Exception) {}
        }
        listen()
        if (useSensor && sensor != null) {
            if (!HrSensor.Recording.active) HrSensor.Recording.start(startedAt)
            HrSensor.connect(applicationContext, sensor)
        }
        if (useHelio) {
            if (!HrSensor.Recording.active) HrSensor.Recording.start(startedAt)
            life.itsmai.app.helio.HelioStrap.startRecording(
                applicationContext, helioAddress!!, helioKey!!,
                intent?.getIntExtra(EXTRA_HELIO_SPORT, 0)?.takeIf { it > 0 },
            )
        }
        return START_STICKY
    }

    private fun hasLocation() =
        checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED

    @SuppressLint("MissingPermission")
    private fun listen() {
        if (useGps && !listeningGps) {
            val manager = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
            try {
                // Every second, also while standing, so the track has the
                // time of every stretch and stop.
                manager?.requestLocationUpdates(LocationManager.GPS_PROVIDER, 1000L, 0f, this, Looper.getMainLooper())
                listeningGps = manager != null
            } catch (e: Exception) {
                listeningGps = false
            }
        }
        if (useGps && !listeningBaro) {
            // A barometer measures climbing far better than GPS altitude.
            val sensors = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
            val baro = sensors?.getDefaultSensor(Sensor.TYPE_PRESSURE)
            if (sensors != null && baro != null) {
                listeningBaro = sensors.registerListener(this, baro, SensorManager.SENSOR_DELAY_NORMAL)
            }
        }
        if (useSteps && !listeningSteps) {
            val sensors = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
            val counter = sensors?.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
            if (sensors != null && counter != null) {
                listeningSteps = sensors.registerListener(this, counter, SensorManager.SENSOR_DELAY_NORMAL)
            }
        }
    }

    private fun finish() {
        life.itsmai.app.helio.HelioStrap.stopRecording()
        HrSensor.Recording.stop()
        HrSensor.release()
        try {
            (getSystemService(Context.LOCATION_SERVICE) as? LocationManager)?.removeUpdates(this)
        } catch (_: Exception) {}
        (getSystemService(Context.SENSOR_SERVICE) as? SensorManager)?.unregisterListener(this)
        listeningGps = false
        listeningSteps = false
        listeningBaro = false
        running = false
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        try {
            (getSystemService(Context.LOCATION_SERVICE) as? LocationManager)?.removeUpdates(this)
        } catch (_: Exception) {}
        (getSystemService(Context.SENSOR_SERVICE) as? SensorManager)?.unregisterListener(this)
        listeningGps = false
        listeningSteps = false
        listeningBaro = false
        super.onDestroy()
    }

    override fun onLocationChanged(location: Location) {
        fix = true
        accuracy = location.accuracy.toDouble()
        // Paused: no distance, no track; the way back counts from the next fix.
        if (paused) return
        // Ignore poor fixes; they add zig-zag distance.
        if (location.hasAccuracy() && location.accuracy > 25f) return
        val previous = last
        if (previous != null) {
            val step = previous.distanceTo(location)
            // Small moves are GPS jitter while standing.
            if (step >= 2f) {
                meters += step
                last = location
            }
        } else {
            last = location
        }
        val t = secondsOf(location.elapsedRealtimeNanos / 1_000_000L)
        // GPS gives the height above the ellipsoid; above sea level differs
        // by the geoid, the same over a run, so it is looked up once.
        if (location.hasAltitude()) lookUpGeoid(location)
        val altitude = if (location.hasAltitude()) location.altitude - (geoid ?: 0.0) else Double.NaN
        if (!hasBaro && !altitude.isNaN()) climb(smoothed(altitude, t, GPS_SMOOTH_S), GPS_STEP)
        synchronized(points) {
            points.add(doubleArrayOf(location.latitude, location.longitude))
            if (points.size > MAX_POINTS) points.removeAt(0)
        }
        synchronized(track) {
            if (track.size < MAX_TRACK * TRACK_FIELDS) {
                track.add(t)
                track.add(location.latitude)
                track.add(location.longitude)
                track.add(altitude)
                track.add(meters)
                track.add(location.accuracy.toDouble())
            }
        }
    }

    /// The sea level height of [location] (Android 14+), looked up once on a
    /// background thread: it reads the geoid model from disk.
    private fun lookUpGeoid(location: Location) {
        if (geoid != null || geoidAsked || Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) return
        if (location.hasVerticalAccuracy() && location.verticalAccuracyMeters > 30f) return
        geoidAsked = true
        val copy = Location(location)
        val context = applicationContext
        Thread {
            try {
                android.location.altitude.AltitudeConverter().addMslAltitudeToLocation(context, copy)
                if (copy.hasMslAltitude()) geoid = copy.altitude - copy.mslAltitudeMeters
            } catch (_: Exception) {}
        }.start()
    }

    /// An exponential average of [value] with a time constant of [tau]
    /// seconds: the barometer sees every step and gust, the GPS wanders.
    private fun smoothed(value: Double, t: Double, tau: Double): Double {
        val prev = smoothValue
        val dt = t - smoothAt
        smoothAt = t
        if (prev == null || dt < 0 || dt > 60) {
            smoothValue = value
            return value
        }
        val a = dt / (tau + dt)
        return (prev + a * (value - prev)).also { smoothValue = it }
    }

    /// Counts climbing with a dead band of [step] metres both ways, so
    /// noise up and down adds nothing.
    private fun climb(altitude: Double, step: Double) {
        val turn = climbRef
        if (turn == null) {
            climbRef = altitude
        } else if (climbing) {
            if (altitude > turn) {
                elevation += altitude - turn
                climbRef = altitude
            } else if (altitude < turn - step) {
                climbing = false
                climbRef = altitude
            }
        } else if (altitude < turn) {
            climbRef = altitude
        } else if (altitude >= turn + step) {
            climbing = true
            elevation += altitude - turn
            climbRef = altitude
        }
    }

    // Older Android versions have no default implementations for these.
    override fun onProviderEnabled(provider: String) {}

    override fun onProviderDisabled(provider: String) {}

    @Deprecated("Deprecated in Android")
    override fun onStatusChanged(provider: String?, status: Int, extras: android.os.Bundle?) {}

    override fun onSensorChanged(event: SensorEvent) {
        // Sensor timestamps use different clocks on different phones.
        val t = secondsOf(SystemClock.elapsedRealtime())
        if (event.sensor.type == Sensor.TYPE_PRESSURE) {
            if (paused) return
            val hpa = event.values.firstOrNull() ?: return
            val altitude = SensorManager.getAltitude(SensorManager.PRESSURE_STANDARD_ATMOSPHERE, hpa).toDouble()
            if (!hasBaro) {
                // Switching from GPS heights to the barometer's: they differ
                // by the weather, so the climb starts counting afresh.
                climbRef = null
                climbing = false
                smoothValue = null
            }
            hasBaro = true
            synchronized(baroLog) {
                if (baroLog.size >= 2 && t - baroLog[baroLog.size - 2] < 2.0) return
                if (baroLog.size < MAX_TRACK * 2) {
                    baroLog.add(t)
                    baroLog.add(altitude)
                }
            }
            climb(smoothed(altitude, t, BARO_SMOOTH_S), BARO_STEP)
            return
        }
        val total = event.values.firstOrNull()?.toLong() ?: return
        lastStepTotal = total
        if (paused) return
        if (stepBase < 0) stepBase = total
        steps = total - stepBase
        synchronized(stepLog) {
            if (stepLog.size >= 2 && t - stepLog[stepLog.size - 2] < 5.0) return
            if (stepLog.size < MAX_TRACK * 2) {
                stepLog.add(t)
                stepLog.add(steps.toDouble())
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    private fun ensureChannel() {
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(CHANNEL_ID, "Workout", NotificationManager.IMPORTANCE_LOW)
        channel.setShowBadge(false)
        channel.setSound(null, null)
        manager.createNotificationChannel(channel)
    }

    companion object {
        private const val CHANNEL_ID = "workout_recording"
        private const val NOTIFICATION_ID = 7342
        private const val MAX_POINTS = 5000
        /// Fixes kept: eight hours at one a second.
        private const val MAX_TRACK = 28800
        const val TRACK_FIELDS = 6
        // The same smoothing and dead band as the course worked out afterwards
        // (climbOf in workout_series.dart), so live and saved agree.
        private const val BARO_STEP = 4.0
        private const val BARO_SMOOTH_S = 15.0
        private const val GPS_STEP = 10.0
        private const val GPS_SMOOTH_S = 30.0
        const val ACTION_STOP = "life.itsmai.app.workout.STOP"
        const val EXTRA_TITLE = "title"
        const val EXTRA_GPS = "gps"
        const val EXTRA_STEPS = "steps"
        const val EXTRA_SENSOR = "sensor"
        const val EXTRA_HELIO_ADDRESS = "helioAddress"
        const val EXTRA_HELIO_KEY = "helioKey"
        const val EXTRA_HELIO_SPORT = "helioSport"

        @Volatile var running = false
        @Volatile var paused = false
        @Volatile private var pausedAt = 0L
        @Volatile private var pausedMs = 0L
        @Volatile private var lastStepTotal = -1L
        @Volatile private var pauseStepTotal = -1L
        @Volatile var title = "Workout"
        private var contentIntent: PendingIntent? = null

        /// Each pause as seconds since the start: from, to, from, to, ...
        val pauses = ArrayList<Double>()
        @Volatile var startedAt = 0L
        @Volatile var startedWall = 0L
        @Volatile var meters = 0.0
        @Volatile var elevation = 0.0
        @Volatile var steps = 0L
        @Volatile var stepBase = -1L
        @Volatile var accuracy = 0.0
        @Volatile var fix = false
        @Volatile var useGps = false
        @Volatile var useSteps = false
        @Volatile var useSensor = false
        private var listeningGps = false
        private var listeningSteps = false
        private var listeningBaro = false
        @Volatile private var hasBaro = false
        private var climbRef: Double? = null
        private var climbing = false
        private var smoothValue: Double? = null
        private var smoothAt = 0.0
        @Volatile private var geoid: Double? = null
        @Volatile private var geoidAsked = false
        private var last: Location? = null
        val points = ArrayList<DoubleArray>()

        /// Per fix: seconds since the start, latitude, longitude, altitude
        /// (NaN without), metres so far, accuracy.
        val track = ArrayList<Double>()

        /// Seconds and barometric altitude, every two seconds or so.
        val baroLog = ArrayList<Double>()

        /// Seconds and steps so far, every five seconds or so.
        val stepLog = ArrayList<Double>()

        /// Seconds since the start for an elapsedRealtime in ms.
        fun secondsOf(elapsedMs: Long) = (elapsedMs - startedAt) / 1000.0

        fun trackArray(): DoubleArray = synchronized(track) { track.toDoubleArray() }
        fun baroArray(): DoubleArray = synchronized(baroLog) { baroLog.toDoubleArray() }
        fun stepArray(): DoubleArray = synchronized(stepLog) { stepLog.toDoubleArray() }

        /// Time recorded without the pauses, in ms.
        fun activeMs(): Long {
            if (!running) return 0L
            val now = SystemClock.elapsedRealtime()
            return (now - startedAt - pausedMs - (if (paused) now - pausedAt else 0L)).coerceAtLeast(0L)
        }

        fun pause(context: Context) {
            if (!running || paused) return
            pausedAt = SystemClock.elapsedRealtime()
            pauseStepTotal = lastStepTotal
            paused = true
            notifyState(context)
        }

        fun resume(context: Context) {
            if (!paused) return
            closePause()
            // Steps walked during the pause do not count.
            if (stepBase >= 0 && lastStepTotal >= 0 && pauseStepTotal >= 0) stepBase += lastStepTotal - pauseStepTotal
            last = null
            climbRef = null
            climbing = false
            smoothValue = null
            notifyState(context)
        }

        /// Ends a running pause now, e.g. when the recording stops.
        fun closePause() {
            if (!paused) return
            val now = SystemClock.elapsedRealtime()
            synchronized(pauses) {
                pauses.add(secondsOf(pausedAt))
                pauses.add(secondsOf(now))
            }
            pausedMs += now - pausedAt
            paused = false
        }

        fun pauseArray(): DoubleArray = synchronized(pauses) { pauses.toDoubleArray() }

        fun buildNotification(context: Context): android.app.Notification {
            val b = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_stat_notify)
                .setContentTitle(title)
                .setOngoing(true)
                .setSilent(true)
                .setContentIntent(contentIntent)
            if (paused) {
                b.setUsesChronometer(false).setShowWhen(false).setContentText("⏸")
            } else {
                b.setUsesChronometer(true).setWhen(System.currentTimeMillis() - activeMs())
            }
            return b.build()
        }

        private fun notifyState(context: Context) {
            try {
                val manager = context.getSystemService(NotificationManager::class.java) ?: return
                manager.notify(NOTIFICATION_ID, buildNotification(context))
            } catch (_: Exception) {}
        }

        fun reset() {
            running = true
            paused = false
            pausedAt = 0L
            pausedMs = 0L
            lastStepTotal = -1L
            pauseStepTotal = -1L
            synchronized(pauses) { pauses.clear() }
            startedAt = SystemClock.elapsedRealtime()
            startedWall = System.currentTimeMillis()
            meters = 0.0
            elevation = 0.0
            steps = 0L
            stepBase = -1L
            accuracy = 0.0
            fix = false
            last = null
            climbRef = null
            climbing = false
            smoothValue = null
            geoid = null
            geoidAsked = false
            hasBaro = false
            synchronized(points) { points.clear() }
            synchronized(track) { track.clear() }
            synchronized(baroLog) { baroLog.clear() }
            synchronized(stepLog) { stepLog.clear() }
        }
    }
}

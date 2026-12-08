package life.itsmai.app

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.health.connect.AggregateRecordsRequest
import android.health.connect.AggregateRecordsResponse
import android.health.connect.HealthConnectException
import android.health.connect.HealthConnectManager
import android.health.connect.HealthPermissions
import android.health.connect.TimeInstantRangeFilter
import android.health.connect.ReadRecordsRequestUsingFilters
import android.health.connect.ReadRecordsResponse
import android.health.connect.datatypes.ActiveCaloriesBurnedRecord
import android.health.connect.datatypes.BloodGlucoseRecord
import android.health.connect.datatypes.BodyFatRecord
import android.health.connect.datatypes.BodyTemperatureRecord
import android.health.connect.datatypes.CyclingPedalingCadenceRecord
import android.health.connect.datatypes.PowerRecord
import android.health.connect.datatypes.SpeedRecord
import android.health.connect.datatypes.StepsCadenceRecord
import android.health.connect.datatypes.FloorsClimbedRecord
import android.health.connect.datatypes.OxygenSaturationRecord
import android.health.connect.datatypes.RespiratoryRateRecord
import android.health.connect.datatypes.Vo2MaxRecord
import android.health.connect.datatypes.WeightRecord
import android.health.connect.datatypes.AggregationType
import android.health.connect.datatypes.DistanceRecord
import android.health.connect.datatypes.ElevationGainedRecord
import android.health.connect.datatypes.ExerciseRoute
import android.health.connect.datatypes.ExerciseSessionRecord
import android.health.connect.datatypes.HeartRateRecord
import android.health.connect.datatypes.HeartRateVariabilityRmssdRecord
import android.health.connect.datatypes.RestingHeartRateRecord
import android.health.connect.datatypes.SleepSessionRecord
import android.health.connect.datatypes.StepsRecord
import android.health.connect.datatypes.TotalCaloriesBurnedRecord
import android.os.Build
import android.os.OutcomeReceiver
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.MethodChannel
import java.time.Instant
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

object HealthBridge {
    const val CHANNEL = "streak/health"
    private const val REQUEST_CODE = 4271
    private const val ROUTE_CODE = 4272
    private const val READ_ROUTES = "android.permission.health.READ_EXERCISE_ROUTES"
    private var pending: MethodChannel.Result? = null
    private var pendingRoute: MethodChannel.Result? = null

    private val supported get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE

    fun attach(activity: Activity, channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            if (!supported) {
                result.success(if (call.method == "status") "unsupported" else null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "status" -> result.success(status(activity, kindsOf(call.argument<List<String>>("kinds"), extras = false)))
                "request" -> request(activity, kindsOf(call.argument<List<String>>("kinds")), result)
                "openSettings" -> result.success(openSettings(activity))
                // its mAI life: gives every health permission back. Android
                // takes them away once the app's process ends.
                "revoke" -> result.success(revoke(activity))
                "readSteps" -> readSteps(activity, call.argument<List<List<Number>>>("ranges").orEmpty(), result)
                // its mAI life: sleep, heart rate and workouts.
                "readSleep" -> readSleep(activity, millis(call.argument<Number>("start")), millis(call.argument<Number>("end")), result)
                "readHeart" -> readHeart(activity, millis(call.argument<Number>("start")), millis(call.argument<Number>("end")), result)
                "readHeartSamples" -> readHeartSamples(activity, millis(call.argument<Number>("start")), millis(call.argument<Number>("end")), result)
                "readHrv" -> readHrv(activity, millis(call.argument<Number>("start")), millis(call.argument<Number>("end")), result)
                "readSamples" -> readSamples(activity, call.argument<String>("type").orEmpty(), millis(call.argument<Number>("start")), millis(call.argument<Number>("end")), result)
                "readActivity" -> readActivity(activity, call.argument<List<List<Number>>>("ranges").orEmpty(), result)
                "readWorkoutSeries" -> readWorkoutSeries(activity, millis(call.argument<Number>("start")), millis(call.argument<Number>("end")), result)
                "readExercise" -> readExercise(activity, millis(call.argument<Number>("start")), millis(call.argument<Number>("end")), result)
                // its mAI life: one workout's route, with the user's OK for
                // routes another app wrote.
                "requestRoute" -> requestRoute(activity, call.argument<String>("id").orEmpty(), result)
                else -> result.notImplemented()
            }
        }
    }

    fun onPermissionResult(requestCode: Int, results: IntArray): Boolean {
        if (requestCode != REQUEST_CODE) return false
        val result = pending ?: return true
        pending = null
        result.success(results.isNotEmpty() && results.all { it == PackageManager.PERMISSION_GRANTED })
        return true
    }

    /// The route Health Connect hands back after asking the user.
    fun onActivityResult(requestCode: Int, data: Intent?): Boolean {
        if (requestCode != ROUTE_CODE) return false
        val result = pendingRoute ?: return true
        pendingRoute = null
        if (!supported) {
            result.success(null)
            return true
        }
        val route = data?.getParcelableExtra(HealthConnectManager.EXTRA_EXERCISE_ROUTE, ExerciseRoute::class.java)
        result.success(route?.let { routeOf(it) })
        return true
    }

    /// Flat [ms, latitude, longitude, …].
    private fun routeOf(route: ExerciseRoute): List<Double> = route.routeLocations.flatMap {
        listOf(it.time.toEpochMilli().toDouble(), it.latitude, it.longitude)
    }

    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun requestRoute(activity: Activity, id: String, result: MethodChannel.Result) {
        if (id.isEmpty() || pendingRoute != null) return result.success(null)
        val intent = Intent(HealthConnectManager.ACTION_REQUEST_EXERCISE_ROUTE)
            .putExtra(HealthConnectManager.EXTRA_SESSION_ID, id)
        pendingRoute = result
        try {
            activity.startActivityForResult(intent, ROUTE_CODE)
        } catch (e: Exception) {
            pendingRoute = null
            result.success(null)
        }
    }

    fun isUsageIntent(intent: Intent?): Boolean {
        if (intent?.action != Intent.ACTION_VIEW_PERMISSION_USAGE) return false
        intent.action = Intent.ACTION_MAIN
        return true
    }

    private fun millis(value: Number?): Long = value?.toLong() ?: 0L

    /// Permissions per data kind. Without kinds only steps are asked for, as
    /// in Streak.
    /// [extras] adds what makes a kind richer but is not needed for it to
    /// work: a workout's heart rate, steps and climb. Status leaves them out,
    /// so a workout import granted before they were asked keeps running.
    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun kindsOf(kinds: List<String>?, extras: Boolean = true): Array<String> {
        val list = kinds ?: listOf("steps")
        return list.flatMap { kind ->
            val more = if (!extras) emptyList() else when (kind) {
                "exercise" -> listOf(
                    HealthPermissions.READ_HEART_RATE,
                    HealthPermissions.READ_STEPS,
                    HealthPermissions.READ_ELEVATION_GAINED,
                    // The course of a workout: pace, power and blood oxygen.
                    HealthPermissions.READ_SPEED,
                    HealthPermissions.READ_POWER,
                    HealthPermissions.READ_OXYGEN_SATURATION,
                ) + (
                    // Every workout's route at once, from Android 15; before
                    // that each route is asked for on the workout's page.
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) listOf(READ_ROUTES) else emptyList()
                )
                // Heart rate variability, for the heart tracker.
                "heart" -> listOf(HealthPermissions.READ_HEART_RATE_VARIABILITY)
                "body" -> listOf(HealthPermissions.READ_BODY_FAT)
                "vitals" -> listOf(HealthPermissions.READ_RESPIRATORY_RATE)
                "activity" -> listOf(HealthPermissions.READ_DISTANCE, HealthPermissions.READ_FLOORS_CLIMBED)
                else -> emptyList()
            }
            more + when (kind) {
                "steps" -> listOf(HealthPermissions.READ_STEPS)
                "body" -> listOf(HealthPermissions.READ_WEIGHT)
                "vitals" -> listOf(HealthPermissions.READ_OXYGEN_SATURATION)
                "fitness" -> listOf(HealthPermissions.READ_VO2_MAX)
                "temperature" -> listOf(HealthPermissions.READ_BODY_TEMPERATURE)
                "glucose" -> listOf(HealthPermissions.READ_BLOOD_GLUCOSE)
                "activity" -> listOf(HealthPermissions.READ_ACTIVE_CALORIES_BURNED)
                "sleep" -> listOf(HealthPermissions.READ_SLEEP)
                "heart" -> listOf(HealthPermissions.READ_HEART_RATE, HealthPermissions.READ_RESTING_HEART_RATE)
                "exercise" -> listOf(
                    HealthPermissions.READ_EXERCISE,
                    HealthPermissions.READ_DISTANCE,
                    HealthPermissions.READ_TOTAL_CALORIES_BURNED,
                    HealthPermissions.READ_ACTIVE_CALORIES_BURNED,
                )
                else -> emptyList()
            }
        }.distinct().toTypedArray()
    }

    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun granted(activity: Activity, permission: String): Boolean =
        activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun status(activity: Activity, permissions: Array<String> = arrayOf(HealthPermissions.READ_STEPS)): String = when {
        activity.getSystemService(HealthConnectManager::class.java) == null -> "unsupported"
        permissions.all { granted(activity, it) } -> "granted"
        else -> "denied"
    }

    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun request(activity: Activity, permissions: Array<String>, result: MethodChannel.Result) {
        if (status(activity, permissions) == "granted") return result.success(true)
        pending?.success(false)
        pending = result
        try { activity.requestPermissions(permissions, REQUEST_CODE) } catch (e: Exception) { pending = null; result.success(false) }
    }

    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun range(start: Long, end: Long) = TimeInstantRangeFilter.Builder()
        .setStartTime(Instant.ofEpochMilli(start))
        .setEndTime(Instant.ofEpochMilli(end))
        .build()

    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun <T : Any> aggregate(
        activity: Activity,
        manager: HealthConnectManager,
        type: AggregationType<T>,
        start: Long,
        end: Long,
        done: (T?) -> Unit,
    ) {
        val request = AggregateRecordsRequest.Builder<T>(range(start, end))
            .addAggregationType(type)
            .build()
        try {
            manager.aggregate(
                request,
                activity.mainExecutor,
                object : OutcomeReceiver<AggregateRecordsResponse<T>, HealthConnectException> {
                    override fun onResult(response: AggregateRecordsResponse<T>) {
                        done(response.get(type))
                    }

                    override fun onError(error: HealthConnectException) {
                        done(null)
                    }
                },
            )
        } catch (e: Exception) {
            done(null)
        }
    }

    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun <T : android.health.connect.datatypes.Record> read(
        activity: Activity,
        manager: HealthConnectManager,
        type: Class<T>,
        start: Long,
        end: Long,
        done: (List<T>?) -> Unit,
    ) {
        val request = ReadRecordsRequestUsingFilters.Builder(type)
            .setTimeRangeFilter(range(start, end))
            .setPageSize(200)
            .build()
        try {
            manager.readRecords(
                request,
                activity.mainExecutor,
                object : OutcomeReceiver<ReadRecordsResponse<T>, HealthConnectException> {
                    override fun onResult(response: ReadRecordsResponse<T>) {
                        done(response.records)
                    }

                    override fun onError(error: HealthConnectException) {
                        done(null)
                    }
                },
            )
        } catch (e: Exception) {
            done(null)
        }
    }

    /// Every record of a type in the range, following pages up to a limit,
    /// since some watches write a reading every few minutes.
    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun <T : android.health.connect.datatypes.Record> readAll(
        activity: Activity,
        manager: HealthConnectManager,
        type: Class<T>,
        start: Long,
        end: Long,
        done: (List<T>?) -> Unit,
    ) {
        val out = ArrayList<T>()
        fun page(token: Long, left: Int) {
            val builder = ReadRecordsRequestUsingFilters.Builder(type)
                .setTimeRangeFilter(range(start, end))
                .setPageSize(1000)
            if (token != -1L) builder.setPageToken(token)
            try {
                manager.readRecords(
                    builder.build(),
                    activity.mainExecutor,
                    object : OutcomeReceiver<ReadRecordsResponse<T>, HealthConnectException> {
                        override fun onResult(response: ReadRecordsResponse<T>) {
                            out.addAll(response.records)
                            val next = response.nextPageToken
                            if (next != -1L && left > 1) page(next, left - 1) else done(out)
                        }

                        override fun onError(error: HealthConnectException) {
                            done(if (out.isEmpty()) null else out)
                        }
                    },
                )
            } catch (e: Exception) {
                done(if (out.isEmpty()) null else out)
            }
        }
        page(-1L, 20)
    }

    /// Point readings of one kind: weight (kg), body fat (%), blood oxygen
    /// (%), breathing rate (per minute), VO2 max (ml/kg/min), body
    /// temperature (°C) and blood glucose (mmol/l, with the meal relation).
    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun readSamples(activity: Activity, type: String, start: Long, end: Long, result: MethodChannel.Result) {
        val manager = activity.getSystemService(HealthConnectManager::class.java) ?: return result.success(null)
        fun <T : android.health.connect.datatypes.Record> go(
            permission: String,
            cls: Class<T>,
            map: (T) -> Map<String, Any?>,
        ) {
            if (!granted(activity, permission)) return result.success(null)
            readAll(activity, manager, cls, start, end) { records ->
                result.success(records?.map(map))
            }
        }
        when (type) {
            "weight" -> go(HealthPermissions.READ_WEIGHT, WeightRecord::class.java) {
                mapOf("time" to it.time.toEpochMilli(), "value" to it.weight.inGrams / 1000.0)
            }
            "bodyFat" -> go(HealthPermissions.READ_BODY_FAT, BodyFatRecord::class.java) {
                mapOf("time" to it.time.toEpochMilli(), "value" to it.percentage.value)
            }
            "spo2" -> go(HealthPermissions.READ_OXYGEN_SATURATION, OxygenSaturationRecord::class.java) {
                mapOf("time" to it.time.toEpochMilli(), "value" to it.percentage.value)
            }
            "respiration" -> go(HealthPermissions.READ_RESPIRATORY_RATE, RespiratoryRateRecord::class.java) {
                mapOf("time" to it.time.toEpochMilli(), "value" to it.rate)
            }
            "vo2max" -> go(HealthPermissions.READ_VO2_MAX, Vo2MaxRecord::class.java) {
                mapOf("time" to it.time.toEpochMilli(), "value" to it.vo2MillilitersPerMinuteKilogram)
            }
            "temperature" -> go(HealthPermissions.READ_BODY_TEMPERATURE, BodyTemperatureRecord::class.java) {
                mapOf("time" to it.time.toEpochMilli(), "value" to it.temperature.inCelsius)
            }
            "glucose" -> go(HealthPermissions.READ_BLOOD_GLUCOSE, BloodGlucoseRecord::class.java) {
                mapOf(
                    "time" to it.time.toEpochMilli(),
                    "value" to it.level.inMillimolesPerLiter,
                    "meal" to it.relationToMeal,
                )
            }
            else -> result.success(null)
        }
    }

    /// Active energy (kcal), distance (m) and floors climbed per range.
    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun readActivity(activity: Activity, ranges: List<List<Number>>, result: MethodChannel.Result) {
        val manager = activity.getSystemService(HealthConnectManager::class.java)
        if (manager == null || ranges.isEmpty() || !granted(activity, HealthPermissions.READ_ACTIVE_CALORIES_BURNED)) {
            return result.success(null)
        }
        val distance = granted(activity, HealthPermissions.READ_DISTANCE)
        val floors = granted(activity, HealthPermissions.READ_FLOORS_CLIMBED)
        val out = List(ranges.size) { HashMap<String, Any?>() }
        val left = AtomicInteger(ranges.size * (1 + (if (distance) 1 else 0) + (if (floors) 1 else 0)))
        fun finish() {
            if (left.decrementAndGet() == 0) result.success(out)
        }
        ranges.forEachIndexed { i, r ->
            val start = r[0].toLong()
            val end = r[1].toLong()
            aggregate(activity, manager, ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL, start, end) { v ->
                out[i]["kcal"] = v?.inCalories?.div(1000.0)
                finish()
            }
            if (distance) {
                aggregate(activity, manager, DistanceRecord.DISTANCE_TOTAL, start, end) { v ->
                    out[i]["meters"] = v?.inMeters
                    finish()
                }
            }
            if (floors) {
                aggregate(activity, manager, FloorsClimbedRecord.FLOORS_CLIMBED_TOTAL, start, end) { v ->
                    out[i]["floors"] = v
                    finish()
                }
            }
        }
    }

    /// Sleep sessions that end inside the range, with their stages.
    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun readSleep(activity: Activity, start: Long, end: Long, result: MethodChannel.Result) {
        val manager = activity.getSystemService(HealthConnectManager::class.java)
        if (manager == null || !granted(activity, HealthPermissions.READ_SLEEP)) return result.success(null)
        read(activity, manager, SleepSessionRecord::class.java, start, end) { records ->
            result.success(records?.map { r ->
                mapOf(
                    "start" to r.startTime.toEpochMilli(),
                    "end" to r.endTime.toEpochMilli(),
                    "source" to r.metadata.dataOrigin.packageName,
                    "stages" to r.stages.map { st ->
                        mapOf(
                            "start" to st.startTime.toEpochMilli(),
                            "end" to st.endTime.toEpochMilli(),
                            "type" to st.type,
                        )
                    },
                )
            })
        }
    }

    /// Average, lowest and highest heart rate and the resting heart rate.
    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun readHeart(activity: Activity, start: Long, end: Long, result: MethodChannel.Result) {
        val manager = activity.getSystemService(HealthConnectManager::class.java)
        if (manager == null || !granted(activity, HealthPermissions.READ_HEART_RATE)) return result.success(null)
        val out = HashMap<String, Any?>()
        val types = listOf(
            "avg" to HeartRateRecord.BPM_AVG,
            "min" to HeartRateRecord.BPM_MIN,
            "max" to HeartRateRecord.BPM_MAX,
        )
        val resting = granted(activity, HealthPermissions.READ_RESTING_HEART_RATE)
        val left = AtomicInteger(types.size + if (resting) 1 else 0)
        fun finish() {
            if (left.decrementAndGet() == 0) result.success(out)
        }
        types.forEach { (key, type) ->
            aggregate(activity, manager, type, start, end) { value ->
                out[key] = value
                finish()
            }
        }
        if (resting) {
            aggregate(activity, manager, RestingHeartRateRecord.BPM_AVG, start, end) { value ->
                out["resting"] = value
                finish()
            }
        }
    }

    /// Every heart rate sample in the range, from any app, as a flat
    /// [time, bpm, time, bpm, ...] list, for the course of a day.
    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun readHeartSamples(activity: Activity, start: Long, end: Long, result: MethodChannel.Result) {
        val manager = activity.getSystemService(HealthConnectManager::class.java)
        if (manager == null || !granted(activity, HealthPermissions.READ_HEART_RATE)) return result.success(null)
        readAll(activity, manager, HeartRateRecord::class.java, start, end) { records ->
            if (records == null) return@readAll result.success(null)
            val out = ArrayList<Number>()
            for (r in records) {
                for (x in r.samples) {
                    val t = x.time.toEpochMilli()
                    if (t in start..end) {
                        out.add(t)
                        out.add(x.beatsPerMinute)
                    }
                }
            }
            result.success(out)
        }
    }

    /// Heart rate variability (RMSSD, in milliseconds) measured in the range.
    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun readHrv(activity: Activity, start: Long, end: Long, result: MethodChannel.Result) {
        val manager = activity.getSystemService(HealthConnectManager::class.java)
        if (manager == null || !granted(activity, HealthPermissions.READ_HEART_RATE_VARIABILITY)) return result.success(null)
        read(activity, manager, HeartRateVariabilityRmssdRecord::class.java, start, end) { records ->
            result.success(records?.map { r ->
                mapOf(
                    "time" to r.time.toEpochMilli(),
                    "ms" to r.heartRateVariabilityMillis,
                )
            })
        }
    }

    /// The course of a workout between [start] and [end], from whichever
    /// app wrote it: heart rate, speed, step and pedal cadence, power and
    /// blood oxygen as [time, value] points, steps and distance as
    /// [start, end, value] intervals. A kind that cannot be read is left out.
    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun readWorkoutSeries(activity: Activity, start: Long, end: Long, result: MethodChannel.Result) {
        val manager = activity.getSystemService(HealthConnectManager::class.java) ?: return result.success(null)
        val out = HashMap<String, Any?>()
        val left = AtomicInteger(8)
        fun finish() {
            if (left.decrementAndGet() == 0) result.success(out)
        }
        fun <T : android.health.connect.datatypes.Record> go(
            key: String,
            cls: Class<T>,
            clip: Boolean = true,
            points: (T) -> List<List<Number>>,
        ) {
            readAll(activity, manager, cls, start, end) { records ->
                if (records != null) {
                    val all = records.flatMap(points)
                    synchronized(out) {
                        out[key] = if (clip) all.filter { it[0].toLong() in start..end } else all
                    }
                }
                finish()
            }
        }
        go("hr", HeartRateRecord::class.java) { r ->
            r.samples.map { listOf(it.time.toEpochMilli(), it.beatsPerMinute) }
        }
        go("speed", SpeedRecord::class.java) { r ->
            r.samples.map { listOf(it.time.toEpochMilli(), it.speed.inMetersPerSecond) }
        }
        go("cadence", StepsCadenceRecord::class.java) { r ->
            r.samples.map { listOf(it.time.toEpochMilli(), it.rate) }
        }
        go("bikeCadence", CyclingPedalingCadenceRecord::class.java) { r ->
            r.samples.map { listOf(it.time.toEpochMilli(), it.revolutionsPerMinute) }
        }
        go("power", PowerRecord::class.java) { r ->
            r.samples.map { listOf(it.time.toEpochMilli(), it.power.inWatts) }
        }
        go("spo2", OxygenSaturationRecord::class.java) { r ->
            listOf(listOf(r.time.toEpochMilli(), r.percentage.value))
        }
        go("steps", StepsRecord::class.java, clip = false) { r ->
            listOf(listOf(r.startTime.toEpochMilli(), r.endTime.toEpochMilli(), r.count))
        }
        go("distance", DistanceRecord::class.java, clip = false) { r ->
            listOf(listOf(r.startTime.toEpochMilli(), r.endTime.toEpochMilli(), r.distance.inMeters))
        }
    }

    /// Workouts in the range with distance, energy, steps and heart rate.
    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun readExercise(activity: Activity, start: Long, end: Long, result: MethodChannel.Result) {
        val manager = activity.getSystemService(HealthConnectManager::class.java)
        if (manager == null || !granted(activity, HealthPermissions.READ_EXERCISE)) return result.success(null)
        read(activity, manager, ExerciseSessionRecord::class.java, start, end) { records ->
            if (records == null) return@read result.success(null)
            val sessions = records.take(60)
            if (sessions.isEmpty()) return@read result.success(emptyList<Any>())
            val out = sessions.map { r ->
                hashMapOf<String, Any?>(
                    "id" to r.metadata.id,
                    "start" to r.startTime.toEpochMilli(),
                    "end" to r.endTime.toEpochMilli(),
                    "type" to r.exerciseType,
                    "title" to r.title?.toString(),
                    "source" to r.metadata.dataOrigin.packageName,
                    "laps" to r.laps.size,
                    "modified" to r.metadata.lastModifiedTime.toEpochMilli(),
                    "hasRoute" to r.hasRoute(),
                    "route" to r.route?.let { routeOf(it) },
                )
            }
            val perSession = 7
            val left = AtomicInteger(sessions.size * perSession)
            fun finish() {
                if (left.decrementAndGet() == 0) result.success(out)
            }
            sessions.forEachIndexed { i, r ->
                val s = r.startTime.toEpochMilli()
                val e = r.endTime.toEpochMilli()
                val map = out[i]
                fun opt(permission: String, block: () -> Unit) {
                    if (granted(activity, permission)) block() else finish()
                }
                opt(HealthPermissions.READ_DISTANCE) {
                    aggregate(activity, manager, DistanceRecord.DISTANCE_TOTAL, s, e) { v ->
                        map["meters"] = v?.inMeters
                        finish()
                    }
                }
                opt(HealthPermissions.READ_TOTAL_CALORIES_BURNED) {
                    aggregate(activity, manager, TotalCaloriesBurnedRecord.ENERGY_TOTAL, s, e) { v ->
                        map["kcal"] = v?.inCalories?.div(1000.0)
                        finish()
                    }
                }
                opt(HealthPermissions.READ_ACTIVE_CALORIES_BURNED) {
                    aggregate(activity, manager, ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL, s, e) { v ->
                        map["activeKcal"] = v?.inCalories?.div(1000.0)
                        finish()
                    }
                }
                opt(HealthPermissions.READ_ELEVATION_GAINED) {
                    aggregate(activity, manager, ElevationGainedRecord.ELEVATION_GAINED_TOTAL, s, e) { v ->
                        map["elevation"] = v?.inMeters
                        finish()
                    }
                }
                opt(HealthPermissions.READ_STEPS) {
                    aggregate(activity, manager, StepsRecord.STEPS_COUNT_TOTAL, s, e) { v ->
                        map["steps"] = v
                        finish()
                    }
                }
                opt(HealthPermissions.READ_HEART_RATE) {
                    aggregate(activity, manager, HeartRateRecord.BPM_AVG, s, e) { v ->
                        map["avgHr"] = v
                        finish()
                    }
                }
                opt(HealthPermissions.READ_HEART_RATE) {
                    aggregate(activity, manager, HeartRateRecord.BPM_MAX, s, e) { v ->
                        map["maxHr"] = v
                        finish()
                    }
                }
            }
        }
    }

    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun revoke(activity: Activity): Boolean {
        val all = kindsOf(listOf("steps", "sleep", "heart", "exercise", "activity", "body", "vitals", "fitness", "temperature", "glucose"))
        val granted = all.filter { activity.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }
        if (granted.isEmpty()) return true
        return try {
            activity.revokeSelfPermissionsOnKill(granted)
            true
        } catch (_: Exception) {
            false
        }
    }

    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun openSettings(activity: Activity): Boolean = try {
        activity.startActivity(
            Intent(HealthConnectManager.ACTION_MANAGE_HEALTH_PERMISSIONS)
                .putExtra(Intent.EXTRA_PACKAGE_NAME, activity.packageName),
        )
        true
    } catch (e: Exception) {
        false
    }

    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun readSteps(activity: Activity, ranges: List<List<Number>>, result: MethodChannel.Result) {
        val manager = activity.getSystemService(HealthConnectManager::class.java)
        if (manager == null || ranges.isEmpty() || status(activity) != "granted") return result.success(null)
        val counts = LongArray(ranges.size)
        val left = AtomicInteger(ranges.size)
        val failed = AtomicBoolean(false)
        fun finish() {
            if (left.decrementAndGet() == 0) result.success(if (failed.get()) null else counts.toList())
        }
        ranges.forEachIndexed { i, range ->
            val filter = TimeInstantRangeFilter.Builder()
                .setStartTime(Instant.ofEpochMilli(range[0].toLong()))
                .setEndTime(Instant.ofEpochMilli(range[1].toLong()))
                .build()
            val request = AggregateRecordsRequest.Builder<Long>(filter)
                .addAggregationType(StepsRecord.STEPS_COUNT_TOTAL)
                .build()
            try {
                manager.aggregate(
                    request,
                    activity.mainExecutor,
                    object : OutcomeReceiver<AggregateRecordsResponse<Long>, HealthConnectException> {
                        override fun onResult(response: AggregateRecordsResponse<Long>) {
                            counts[i] = response.get(StepsRecord.STEPS_COUNT_TOTAL) ?: 0L
                            finish()
                        }

                        override fun onError(error: HealthConnectException) {
                            failed.set(true)
                            finish()
                        }
                    },
                )
            } catch (e: Exception) {
                failed.set(true)
                finish()
            }
        }
    }
}

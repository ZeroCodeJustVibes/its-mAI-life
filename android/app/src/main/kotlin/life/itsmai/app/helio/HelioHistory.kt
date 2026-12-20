// its mAI life: pulls the Helio Strap's history. Adapted from unstrap (github.com/sayed0am/unstrap, MIT):
// app/src/main/kotlin/org/openstrap/app/device/HistorySync.kt and ZeppChannelJobs.kt, without Room: the records are
// collected and handed to Flutter, and the cursors are written only once Flutter has stored them (commit).
package life.itsmai.app.helio

import android.content.Context
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.launch
import org.openstrap.protocol.ChannelSession
import org.openstrap.protocol.catching
import org.openstrap.protocol.history.ActivityLayout
import org.openstrap.protocol.history.ActivitySample
import org.openstrap.protocol.history.FetchCodec
import org.openstrap.protocol.history.GdspClient
import org.openstrap.protocol.history.GdspFetch
import org.openstrap.protocol.history.GdspMessage
import org.openstrap.protocol.history.HistoryDataType
import org.openstrap.protocol.history.HistoryRecord
import org.openstrap.protocol.history.HistoryTypeSpec
import org.openstrap.protocol.history.HistoryTypeSpecs
import org.openstrap.protocol.history.ParseContext
import org.openstrap.protocol.history.ParseResult
import org.openstrap.protocol.history.PreviousChunk
import org.openstrap.protocol.history.TodayActivityExtended
import org.openstrap.protocol.history.WorkoutFetch
import org.openstrap.protocol.services.Endpoints
import org.openstrap.protocol.services.PaiCodec
import org.openstrap.protocol.services.ReadinessCodec
import org.openstrap.protocol.services.SleepModuleCodec
import org.openstrap.protocol.services.StrapReadiness
import org.openstrap.protocol.toHex
import org.openstrap.protocol.u8
import java.time.ZoneId

/** Cursors kept per strap in shared preferences; writes stay pending until [commit]. */
internal class PrefCursors(context: Context, address: String) : SyncCursors {
    private val prefs = context.getSharedPreferences("helio_cursors_" + address.replace(":", ""), Context.MODE_PRIVATE)
    private val pending = HashMap<String, Long>()

    override suspend fun get(key: String): Long? = synchronized(pending) { pending[key] }
        ?: prefs.getLong(key, Long.MIN_VALUE).takeIf { it != Long.MIN_VALUE }

    override suspend fun set(key: String, epochSeconds: Long) {
        synchronized(pending) { pending[key] = epochSeconds }
    }

    fun commit() {
        val e = prefs.edit()
        synchronized(pending) {
            pending.forEach { (k, v) -> e.putLong(k, v) }
            pending.clear()
        }
        e.apply()
    }

    /** Moves the cursors under [keys] back to [to] (never forward), so the next sync reads those days again. */
    fun rewind(keys: List<String>, to: Long) {
        val e = prefs.edit()
        for (k in keys) {
            val v = prefs.getLong(k, Long.MIN_VALUE)
            if (v == Long.MIN_VALUE || v > to) e.putLong(k, to)
        }
        e.apply()
    }

    fun forget() {
        synchronized(pending) { pending.clear() }
        prefs.edit().clear().apply()
    }
}

/** What one sync brought, before Flutter stores it. */
internal class HistoryHaul {
    val records = mutableListOf<HistoryRecord>()
    val workouts = mutableListOf<WorkoutFetch.Workout>()
    val readiness = mutableListOf<StrapReadiness>()
    var failedTypes = 0
    var fastRecharge = false
}

internal class HelioHistory(
    private val session: ChannelSession,
    private val gatt: GattClient,
    private val cursors: SyncCursors,
    private val log: (String) -> Unit,
    private val progress: (String, Float) -> Unit,
) {
    private val zone = ZoneId.systemDefault()
    private val useChannel = session.services.has(Endpoints.HISTORY)
    private val control = Channel<GdspMessage>(Channel.UNLIMITED)
    private val data = Channel<ByteArray>(Channel.UNLIMITED)
    private val client = GdspClient(::send, control, data, log)
    private val haul = HistoryHaul()

    suspend fun run(): HistoryHaul = coroutineScope {
        val listeners = launch {
            launch { gatt.notifications.filter { it.characteristic == StrapUuids.HISTORY_DATA }.collect { data.send(it.value) } }
            if (useChannel) {
                launch { session.messagesFor(Endpoints.HISTORY).collect { control.send(FetchCodec.parse(it)) } }
            } else {
                launch {
                    gatt.notifications.filter { it.characteristic == StrapUuids.HISTORY_CONTROL }
                        .collect { control.send(FetchCodec.parse(it.value)) }
                }
            }
        }
        try {
            sync()
        } finally {
            listeners.cancel()
        }
        haul
    }

    private suspend fun sync() {
        gatt.enableNotifications(StrapUuids.MAIN_SERVICE, StrapUuids.HISTORY_DATA)
        if (!useChannel) gatt.enableNotifications(StrapUuids.MAIN_SERVICE, StrapUuids.HISTORY_CONTROL)
        val sleepPlan = sleepPlanSupported()
        val paiVersion = moduleVersion(Endpoints.PAI, PaiCodec.versionRequest, PaiCodec::parseVersion)
        val version = client.queryVersion()?.takeIf { it.isSuccess }
        val advertised = version?.supportedTypes()
        val readinessVersion = moduleVersion(Endpoints.READINESS, ReadinessCodec.versionRequest, ReadinessCodec::parseVersion)
        log("history version ${version?.version}, types ${advertised?.sorted()}")
        val gates = ZeppJobs.Gates(
            advertised, session.features, session.services::has, readinessVersion, paiVersion, sleepPlan, statisticsDue(),
        )
        val jobs = ZeppJobs.list(gates)
        val planned = jobs.mapNotNull { (it as? ZeppJob.Gdsp)?.spec?.type }.toSet()
        val skipped = NIGHT_TYPES.filter { it !in planned }
        if (skipped.isNotEmpty()) log("history skipped (gated): $skipped")
        HistoryTypeSpecs.featureDisagreements(advertised, session.features).takeIf { it.isNotEmpty() }
            ?.let { log("history advertised but feature bit clear: $it") }
        jobs.forEachIndexed { i, job ->
            progress(jobLabel(job), i.toFloat() / jobs.size)
            val ok = catching {
                when (job) {
                    is ZeppJob.Gdsp ->
                        if (job.spec.followedBy == HistoryDataType.SPORT_DETAIL) syncWorkouts(job.spec) else syncType(job.spec)
                    is ZeppJob.Readiness -> readiness(job.op)
                    ZeppJob.Pai -> pai()
                }
            }.getOrElse { e ->
                if (!gatt.connected.value) throw e
                log("history ${jobLabel(job)}: $e")
                false
            }
            val ignored = job is ZeppJob.Gdsp && job.spec.type == HistoryDataType.SLEEP_RESPIRATORY_RATE_EVENT
            if (!ok && !ignored) haul.failedTypes++
        }
        progress("done", 1f)
    }

    private suspend fun send(bytes: ByteArray) {
        if (useChannel) session.send(Endpoints.HISTORY, bytes)
        else gatt.write(StrapUuids.MAIN_SERVICE, StrapUuids.HISTORY_CONTROL, bytes, withResponse = true)
    }

    private suspend fun read(type: HistoryDataType, now: Long): Long = ZeppCursors.read(cursors, keyOf(type), now, zone)

    private suspend fun startOf(type: HistoryDataType, now: Long): Long = when {
        type == HistoryDataType.DEVICE_STATISTIC -> now
        type == HistoryDataType.SLEEP_PLAN && cursors.get(keyOf(type)) == null -> ZeppCursors.default(now, zone)
        else -> {
            val stored = HashMap<HistoryDataType, Long>()
            for (t in ZEPP_READS[type] ?: listOf(type)) stored[t] = read(t, now)
            ZeppCursors.start(type, now, zone) { stored.getValue(it) }
        }
    }

    private suspend fun save(type: HistoryDataType, value: Long, now: Long) =
        cursors.set(keyOf(ZeppCursors.keyType(type)), ZeppCursors.onWrite(value, now))

    @Suppress("CyclomaticComplexMethod", "LoopWithTooManyJumpStatements")
    private suspend fun syncType(spec: HistoryTypeSpec): Boolean {
        val now = System.currentTimeMillis() / 1000
        val start = startOf(spec.type, now)
        var cursor = start
        var retries = if (spec.code in SINGLE_TRY) 1 else RETRIES
        var previous: PreviousChunk? = null
        val got = mutableListOf<HistoryRecord>()
        var next: Long? = null
        var ok = true
        var dayHops = 0
        loop@ while (true) {
            check(gatt.connected.value) { "link dropped" }
            if (haul.fastRecharge) { ok = false; break }
            val chunk = when (val f = client.fetch(spec.code, cursor, zone, previous)) {
                is GdspFetch.Chunk -> f
                GdspFetch.Empty -> {
                    // The strap answers nothing for a night type when the cursor sits after the day's last record,
                    // although later nights are stored (seen on firmware 3.27.0.1). Ask again from the next midnight,
                    // up to today.
                    val day = java.time.Instant.ofEpochSecond(cursor).atZone(zone).toLocalDate()
                    val today = java.time.Instant.ofEpochSecond(now).atZone(zone).toLocalDate()
                    if (spec.type !in NIGHT_TYPES || !day.isBefore(today) || ++dayHops > MAX_DAY_HOPS) break@loop
                    cursor = day.plusDays(1).atStartOfDay(zone).toEpochSecond()
                    previous = null
                    log("history ${spec.type}: empty, again from ${day.plusDays(1)}")
                    continue@loop
                }
                is GdspFetch.Failed -> {
                    log("history ${spec.type}: ${f.reason}")
                    if (f.fastRecharge) haul.fastRecharge = true
                    if (f.cyclic || --retries <= 0 || haul.fastRecharge) { ok = false; break@loop }
                    continue@loop
                }
            }
            val headerTime = chunk.headerTime
            val payload = chunk.payload
            if (chunk.unit == null) {
                log("history ${spec.type}: ${payload.size} bytes for size ${chunk.sizeField}, not read")
                ok = false
                break@loop
            }
            val context = ParseContext(headerTime, activityRecordSize = recordSize(spec.code, payload, chunk.sizeField))
            val result = spec.parser!!.parse(payload, context)
            if (result is ParseResult.Failure) {
                log("history ${spec.type}: parse failed: ${result.reason}")
                ok = false
                break@loop
            }
            val records = (result as ParseResult.Success).records
            got += records
            val following = ZeppCursors.next(spec.type, headerTime, records, result.nextCursor)
            if (following != null) next = following
            if (!HistoryTypeSpecs.shouldContinue(spec, cursor, following)) break@loop
            previous = PreviousChunk(cursor, headerTime)
            cursor = following ?: break@loop
        }
        if (got.isNotEmpty()) dataOut(spec.type, got, next)
        else if (ok && spec.type in NIGHT_TYPES) log("history ${spec.type}: none since ${java.time.Instant.ofEpochSecond(start).atZone(zone).toLocalDateTime()}")
        if (spec.type == HistoryDataType.DEVICE_STATISTIC && ok) save(spec.type, now, now)
        return ok
    }

    private suspend fun dataOut(type: HistoryDataType, received: List<HistoryRecord>, next: Long?) {
        val now = System.currentTimeMillis() / 1000
        val records = if (type == HistoryDataType.ACTIVITY) ZeppCursors.activityKept(received, now) else received
        val saved = ZeppCursors.saved(type, records, next, now)
        haul.records += storable(type, records, now)
        log("history $type: ${records.size} records")
        if (saved == null) return
        if (type == HistoryDataType.SLEEP_RESULT && cursors.get(keyOf(type)) == saved) return
        save(type, saved, now)
    }

    private suspend fun statisticsDue(): Boolean {
        val last = cursors.get(keyOf(HistoryDataType.DEVICE_STATISTIC)) ?: return true
        return Days.start(last, zone) < Days.start(System.currentTimeMillis() / 1000, zone)
    }

    private fun jobLabel(job: ZeppJob) = when (job) {
        is ZeppJob.Gdsp -> job.spec.type.name.lowercase()
        is ZeppJob.Readiness -> "readiness"
        ZeppJob.Pai -> "pai"
    }

    @Suppress("ReturnCount", "LoopWithTooManyJumpStatements")
    private suspend fun syncWorkouts(spec: HistoryTypeSpec): Boolean {
        var cursor = startOf(spec.type, System.currentTimeMillis() / 1000)
        val pairs = mutableListOf<WorkoutFetch.Workout>()
        var unreadable = 0
        while (true) {
            if (haul.fastRecharge) return false
            when (val w = client.fetchWorkout(cursor, zone)) {
                WorkoutFetch.None -> break
                is WorkoutFetch.Failed -> {
                    log("history workout: ${w.reason}")
                    if (w.fastRecharge) haul.fastRecharge = true
                    return false
                }
                is WorkoutFetch.Unreadable -> {
                    unreadable++
                    if (w.nextCursor <= cursor) break
                    cursor = w.nextCursor
                }
                is WorkoutFetch.Workout -> {
                    if (w.retryDetail) return false
                    pairs += w
                    if (w.nextCursor <= cursor) break
                    cursor = w.nextCursor
                }
            }
        }
        if (pairs.isEmpty()) return unreadable == 0
        val now = System.currentTimeMillis() / 1000
        haul.workouts += pairs.filter { it.summary.timestamp in MIN_VALID_EPOCH..now + FUTURE_SLACK }
        val last = pairs.maxOf { it.summary.trackId } + 1
        val saved = if (last > now) now else last
        save(HistoryDataType.SPORT_SUMMARY, saved, now)
        save(HistoryDataType.SPORT_DETAIL, saved, now)
        return unreadable == 0
    }

    private fun recordSize(code: Int, payload: ByteArray, sizeField: Long): Int =
        if (code != HistoryDataType.ACTIVITY.code) 4 else ActivityLayout.recordSize(payload, sizeField, session.features)

    // Channel jobs (ZeppChannelJobs in unstrap): readiness and PAI on their own modules.

    private suspend fun readiness(op: Int): Boolean {
        val now = System.currentTimeMillis() / 1000
        val key = "gdsp_readiness_%02x".format(java.util.Locale.ROOT, op)
        val since = ZeppCursors.read(cursors, key, now, zone)
        val reply = session.request(Endpoints.READINESS, ReadinessCodec.request(op, since), CHANNEL_JOB_MS) {
            it.isNotEmpty() && it.u8(0) == op + 1
        }
        val last: Long? = if (op == ReadinessCodec.SCORE) {
            val scores = ReadinessCodec.parseScores(reply) ?: return false
            haul.readiness += scores.filter { it.score != null }
            scores.maxOfOrNull { it.day } ?: 0
        } else {
            // Data and stress threshold are opaque; only their cursor moves.
            val records = ReadinessCodec.parseRecords(op, reply) ?: return false
            records.maxOfOrNull { it.first } ?: 0
        }
        last?.takeIf { it > 0 }?.let { cursors.set(key, ZeppCursors.onWrite(it + 1, now)) }
        return true
    }

    private suspend fun pai(): Boolean {
        val now = System.currentTimeMillis() / 1000
        val key = keyOf(HistoryDataType.PAI)
        val reply = session.request(Endpoints.PAI, PaiCodec.query(ZeppCursors.read(cursors, key, now, zone)), CHANNEL_JOB_MS) {
            PaiCodec.isReply(it)
        }
        val records = PaiCodec.parse(reply) ?: return false
        log("pai: ${records.size} records")
        if (records.isNotEmpty()) {
            haul.records += records
            cursors.set(key, ZeppCursors.onWrite(records.maxOf { it.timestamp } + 1, now))
        }
        return true
    }

    private suspend fun sleepPlanSupported(): Boolean {
        val known = cursors.get(SLEEP_MODULE_KEY)
        val version = known ?: if (session.services.has(Endpoints.SLEEP)) {
            catching {
                session.request(Endpoints.SLEEP, SleepModuleCodec.versionRequest, CHANNEL_JOB_MS) { it.isNotEmpty() && it.u8(0) == 2 }
            }.getOrNull()?.let(SleepModuleCodec::parseVersion)?.toLong()?.also { cursors.set(SLEEP_MODULE_KEY, it) }
        } else {
            null
        }
        return (version ?: 0) >= SLEEP_PLAN_VERSION
    }

    private suspend fun moduleVersion(endpoint: Int, request: ByteArray, parse: (ByteArray) -> Int?): Int? {
        if (!session.services.has(endpoint)) return null
        return catching { session.request(endpoint, request, CHANNEL_JOB_MS) { parse(it) != null } }
            .onFailure { log("module %04x version: %s".format(java.util.Locale.ROOT, endpoint, it)) }
            .getOrNull()?.let(parse)
    }

    companion object {
        fun keyOf(type: HistoryDataType) = "gdsp_${type.code}"

        private const val MAX_DAY_HOPS = 7

        /** The types the strap records at night: HRV, breathing, SpO2 and the sleep result. */
        val NIGHT_TYPES = listOf(
            HistoryDataType.SLEEP_RESULT, HistoryDataType.HRV_RMSSD, HistoryDataType.HRV_SDNN,
            HistoryDataType.SLEEP_BREATH_RATE, HistoryDataType.SPO2_SINGLE, HistoryDataType.SPO2_OSA,
            HistoryDataType.SPO2_OSA_EVENT, HistoryDataType.OSA_RESULT,
        )

        private val ZEPP_READS: Map<HistoryDataType, List<HistoryDataType>> = mapOf(
            HistoryDataType.DAILY_MAX_EXERCISE_HR to listOf(HistoryDataType.ACTIVITY),
            HistoryDataType.SEC_HR to listOf(HistoryDataType.SEC_HR),
            HistoryDataType.SEC_HR_V2 to listOf(HistoryDataType.SEC_HR),
            HistoryDataType.SLEEP_RESPIRATORY_RATE_EVENT to listOf(HistoryDataType.SLEEP_BREATH_RATE),
            HistoryDataType.SPORT_DETAIL to listOf(HistoryDataType.SPORT_SUMMARY),
        )

        /** 2024-01-01: anything older comes from a strap whose clock was never set. */
        const val MIN_VALID_EPOCH = 1_704_067_200L
        private const val FUTURE_SLACK = 120L
        private const val RETRIES = 3
        private val SINGLE_TRY = setOf(79, 96)
        private const val SLEEP_MODULE_KEY = "gdsp_sleep_module"
        private const val SLEEP_PLAN_VERSION = 2
        private const val CHANNEL_JOB_MS = 20_000L
        private const val BLANK_VERSION = 0xFF
        private val MINUTE_SERIES = setOf(HistoryDataType.ACTIVITY, HistoryDataType.TODAY_ACTIVITY_EXTENDED)

        fun <R : HistoryRecord> storable(type: HistoryDataType, records: List<R>, now: Long): List<R> =
            if (type in MINUTE_SERIES) {
                records.filter { !isBlank(it) && it.timestamp >= MIN_VALID_EPOCH }
            } else {
                records.filter { it.timestamp in MIN_VALID_EPOCH..now + FUTURE_SLACK }
            }

        private fun isBlank(r: HistoryRecord): Boolean =
            (r is TodayActivityExtended && r.version == BLANK_VERSION) || (r is ActivitySample && r.isBlank)
    }
}

// its mAI life: the Amazfit Helio Strap, through the protocol of unstrap (github.com/sayed0am/unstrap, MIT).
// Connects, authenticates with the strap's Zepp key, sets the clock, reads battery and device facts, pulls the
// history, streams live heart rate, finds and restarts the strap, and reads and writes its health settings,
// alarms and the wearer's profile. The link stays up while something uses it and closes a while after.
// SPDX-License-Identifier: GPL-3.0-only
package life.itsmai.app.helio

import android.content.Context
import android.util.Log
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import org.openstrap.protocol.ChannelSession
import org.openstrap.protocol.catching
import org.openstrap.protocol.services.Alarm
import org.openstrap.protocol.services.AlarmCapabilities
import org.openstrap.protocol.services.AlarmCodec
import org.openstrap.protocol.services.BatteryInfo
import org.openstrap.protocol.services.ConnectCodec
import org.openstrap.protocol.services.DeviceFeatures
import org.openstrap.protocol.services.Endpoints
import org.openstrap.protocol.services.FindDevice
import org.openstrap.protocol.services.Gender
import org.openstrap.protocol.services.LiveHeartRate
import org.openstrap.protocol.services.RealtimeSteps
import org.openstrap.protocol.services.SettingsCodec
import org.openstrap.protocol.services.SettingsGroup
import org.openstrap.protocol.services.TimeSync
import org.openstrap.protocol.services.UserProfile
import org.openstrap.protocol.toHex
import org.openstrap.protocol.u8
import java.time.ZonedDateTime

class HelioException(message: String) : Exception(message)

object HelioStrap {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val lock = Mutex()
    private val logLines = ArrayDeque<String>()

    private var gatt: GattClient? = null
    private var link: GattStrapLink? = null
    private var session: ChannelSession? = null
    private var sessionJob: Job? = null
    private var address: String? = null
    private var idle: Job? = null
    private var settingsVersion: Int? = null
    private var alarmCaps: AlarmCapabilities? = null

    @Volatile var status = "idle"
        private set
    @Volatile var step = ""
        private set
    @Volatile var progress = 0f
        private set
    @Volatile var lastError: String? = null
        private set
    @Volatile var battery: Int? = null
        private set
    @Volatile var charging = false
        private set
    @Volatile var firmware: String? = null
        private set
    @Volatile var hardware: String? = null
        private set
    @Volatile var serial: String? = null
        private set

    /** The live heart rate, 0 when none, and when it last came. */
    @Volatile var heartRate = 0
        private set
    @Volatile var heartRateAt = 0L
        private set
    @Volatile var liveWanted = false
        private set
    private var liveJob: Job? = null

    /** The last sync's records, until Flutter commits them. */
    private var pendingCursors: PrefCursors? = null

    fun log(line: String) {
        Log.i("helio", line)
        synchronized(logLines) {
            logLines.addLast("${System.currentTimeMillis() / 1000} $line")
            while (logLines.size > LOG_LINES) logLines.removeFirst()
        }
    }

    fun logText(): String = synchronized(logLines) { logLines.joinToString("\n") }

    fun state(): Map<String, Any?> = mapOf(
        "status" to status, "step" to step, "progress" to progress.toDouble(), "error" to lastError,
        "address" to address, "connected" to (session != null && gatt?.connected?.value == true),
        "battery" to battery, "charging" to charging, "firmware" to firmware, "hardware" to hardware, "serial" to serial,
        "hr" to heartRate.takeIf { System.currentTimeMillis() - heartRateAt < HR_STALE_MS },
        "live" to liveWanted, "find" to (session?.services?.has(Endpoints.FIND_DEVICE) == true),
    )

    /** Runs [block] on a connected, authenticated strap, connecting first if needed. */
    private suspend fun <T> withStrap(context: Context, addr: String, key: String, block: suspend (ChannelSession, GattClient) -> T): T =
        lock.withLock {
            idle?.cancel()
            try {
                val s = ensure(context.applicationContext, addr, key)
                val g = gatt ?: throw HelioException("not connected")
                lastError = null
                block(s, g)
            } catch (e: Exception) {
                lastError = e.message ?: e.toString()
                log("failed: $e")
                if (gatt?.connected?.value != true) drop()
                throw e
            } finally {
                scheduleIdle()
            }
        }

    private fun scheduleIdle() {
        idle?.cancel()
        if (liveWanted) return
        idle = scope.launch {
            delay(IDLE_MS)
            lock.withLock { if (!liveWanted) drop() }
        }
    }

    private suspend fun ensure(context: Context, addr: String, key: String): ChannelSession {
        val s = session
        if (s != null && address == addr && gatt?.connected?.value == true) return s
        drop()
        val keyBytes = parseKey(key)
        status = "connecting"
        step = "connect"
        address = addr
        val g = GattClient(context, addr) { log(it) }
        gatt = g
        g.connect()
        val l = GattStrapLink(g)
        link = l
        l.enableChannelNotifications()
        val job = SupervisorJob()
        sessionJob = job
        val session = ChannelSession(l) { log(it) }
        session.start(CoroutineScope(Dispatchers.IO + job))
        step = "auth"
        try {
            session.handshake(keyBytes)
        } catch (e: Exception) {
            throw HelioException("auth: ${e.message ?: e}")
        }
        this.session = session
        afterAuth(g, session)
        CoroutineScope(Dispatchers.IO + job).launch { watch(session) }
        status = "connected"
        step = ""
        return session
    }

    private fun parseKey(key: String): ByteArray {
        val hex = key.trim().removePrefix("0x").replace(" ", "")
        if (hex.length != 32 || !hex.all { it.isDigit() || it.lowercaseChar() in 'a'..'f' }) {
            throw HelioException("the key must be 32 hex digits")
        }
        return ByteArray(16) { hex.substring(it * 2, it * 2 + 2).toInt(16).toByte() }
    }

    private suspend fun drop() {
        liveJob?.cancel()
        liveJob = null
        sessionJob?.cancel()
        sessionJob = null
        session?.stop()
        session = null
        gatt?.close()
        gatt = null
        link = null
        settingsVersion = null
        alarmCaps = null
        if (status != "idle") log("disconnected")
        status = "idle"
        step = ""
    }

    /** As unstrap's setup: clock, settings version, battery, device information, features, payload MTU. */
    private suspend fun afterAuth(g: GattClient, s: ChannelSession) {
        step = "setup"
        if (s.services.has(Endpoints.TIME)) {
            catching { s.request(Endpoints.TIME, TimeSync.versionRequest, SHORT_MS) { it.isNotEmpty() && it.u8(0) == TimeSync.VERSION + 1 } }
        }
        setClock(g, s)
        if (s.services.has(Endpoints.SETTINGS)) {
            catching {
                val r = s.request(Endpoints.SETTINGS, SettingsCodec.versionRequest, SHORT_MS) { it.isNotEmpty() && it.u8(0) == SettingsCodec.VERSION + 1 }
                settingsVersion = SettingsCodec.parseVersion(r)?.version
            }.onFailure { log("settings version: $it") }
        }
        readBattery(g, s)
        firmware = catching { readString(g, StrapUuids.SOFTWARE_REVISION) }.getOrNull()
        hardware = catching { readString(g, StrapUuids.HARDWARE_REVISION) }.getOrNull()
        serial = catching { readString(g, StrapUuids.SERIAL_NUMBER) }.getOrNull()
        log("firmware=$firmware hardware=$hardware battery=$battery")
        if (s.services.has(DeviceFeatures.ENDPOINT)) {
            catching {
                val r = s.request(DeviceFeatures.ENDPOINT, DeviceFeatures.request, SHORT_MS) { it.isNotEmpty() && it.u8(0) == DeviceFeatures.REPLY }
                s.features = DeviceFeatures.parseMessage(r)
            }.onFailure { log("features: $it") }
        }
        if (s.services.has(Endpoints.CONNECT)) {
            catching {
                val r = s.request(Endpoints.CONNECT, ConnectCodec.MTU_QUERY, SHORT_MS) { it.size >= 3 && it.u8(0) == MTU_PUSH }
                val n = r.u8(1) or (r.u8(2) shl 8)
                if (n + 3 in 23..247) link?.payloadMtu = n
            }.onFailure { log("mtu: $it") }
        }
    }

    private suspend fun readString(g: GattClient, uuid: java.util.UUID) =
        g.read(StrapUuids.DEVICE_INFO_SERVICE, uuid).toString(Charsets.UTF_8).trimEnd('\u0000')

    private suspend fun setClock(g: GattClient, s: ChannelSession) {
        val now = ZonedDateTime.now()
        catching {
            if (s.services.has(Endpoints.TIME)) {
                s.request(Endpoints.TIME, TimeSync.setRequest(now)) { it.u8(0) == TIME_SET_REPLY }
            } else {
                g.write(StrapUuids.MAIN_SERVICE, StrapUuids.CURRENT_TIME, TimeSync.struct(now), withResponse = true)
            }
        }.onFailure { log("time set failed: $it") }
    }

    private suspend fun readBattery(g: GattClient, s: ChannelSession) {
        val info = catching {
            if (s.services.has(Endpoints.BATTERY)) {
                catching { s.request(Endpoints.BATTERY, BatteryInfo.VERSION, SHORT_MS) { it.isNotEmpty() && it.u8(0) == BatteryInfo.VERSION_REPLY } }
                BatteryInfo.parseChannel(s.request(Endpoints.BATTERY, BatteryInfo.GET, SHORT_MS) { it.u8(0) == 0x04 })
            } else {
                BatteryInfo.parse(g.read(StrapUuids.MAIN_SERVICE, StrapUuids.BATTERY))
            }
        }.getOrNull()
        info?.let {
            battery = it.level
            charging = it.charging == true
        }
    }

    /** Battery pushes and the strap's own MTU changes, for as long as the session lives. */
    private suspend fun watch(s: ChannelSession) {
        if (!s.services.has(Endpoints.BATTERY)) return
        s.messagesFor(Endpoints.BATTERY).collect { p ->
            BatteryInfo.parseChannel(p)?.let {
                battery = it.level
                charging = it.charging == true
            }
        }
    }

    // ---- Commands ----

    /** Connects (or keeps the link) and returns the state. */
    suspend fun connect(context: Context, addr: String, key: String): Map<String, Any?> =
        withStrap(context, addr, key) { s, g -> readBattery(g, s); state() }

    suspend fun disconnect() = lock.withLock {
        liveWanted = false
        drop()
    }

    /** Pulls the history; the cursors move only with [commit]. */
    suspend fun sync(context: Context, addr: String, key: String): Map<String, Any?> =
        withStrap(context, addr, key) { s, g ->
            status = "syncing"
            try {
                val cursors = PrefCursors(context.applicationContext, addr)
                val haul = HelioHistory(s, g, cursors, ::log) { what, p -> step = what; progress = p }.run()
                pendingCursors = cursors
                setClock(g, s)
                readBattery(g, s)
                HelioExport.toMap(haul) + mapOf("battery" to battery)
            } finally {
                status = "connected"
                step = ""
                progress = 0f
            }
        }

    /** Flutter stored the last sync: its cursors are written. */
    fun commit() {
        pendingCursors?.commit()
        pendingCursors = null
    }

    /** The strap was forgotten: its cursors go too, so a new pairing starts fresh. */
    fun forget(context: Context, addr: String) {
        PrefCursors(context.applicationContext, addr).forget()
    }

    suspend fun find(context: Context, addr: String, key: String, on: Boolean): Boolean =
        withStrap(context, addr, key) { s, _ ->
            if (!s.services.has(Endpoints.FIND_DEVICE)) throw HelioException("the strap has no find")
            if (on) {
                val r = s.request(Endpoints.FIND_DEVICE, FindDevice.BUZZ, SHORT_MS) { it.isNotEmpty() && it.u8(0) == 0x04 }
                val ok = FindDevice.isBuzzOk(r)
                if (ok) scope.launch {
                    delay(FindDevice.FIND_TIMEOUT_MS)
                    catching { session?.send(Endpoints.FIND_DEVICE, FindDevice.STOP, wantReply = false) }
                }
                ok
            } else {
                s.send(Endpoints.FIND_DEVICE, FindDevice.STOP, wantReply = false)
                true
            }
        }

    suspend fun restart(context: Context, addr: String, key: String): Boolean =
        withStrap(context, addr, key) { s, _ ->
            val group = readGroup(s, SettingsCodec.GROUP_GENERAL, listOf(SettingsCodec.KEY_RESTART))
            val request = SettingsCodec.restartFor(group) ?: throw HelioException("the strap can't be restarted")
            catching { s.request(Endpoints.SETTINGS, request, SHORT_MS) { it.isNotEmpty() && it.u8(0) == SettingsCodec.WRITE + 1 } }
            true
        }.also { disconnect() }

    private suspend fun readGroup(s: ChannelSession, group: Int, keys: List<Int> = emptyList()): SettingsGroup {
        val reply = s.request(Endpoints.SETTINGS, SettingsCodec.query(group, keys, withOptions = keys.isEmpty())) {
            SettingsCodec.isReplyTo(group, it)
        }
        return SettingsCodec.parse(reply, settingsVersion) ?: throw HelioException("settings not readable")
    }

    /** The health group: heart rate interval, alerts, stress, blood oxygen, as key → value (and choices). */
    suspend fun healthSettings(context: Context, addr: String, key: String): Map<String, Any?> =
        withStrap(context, addr, key) { s, _ -> groupMap(readGroup(s, SettingsCodec.GROUP_HEALTH)) }

    private fun groupMap(g: SettingsGroup): Map<String, Any?> = mapOf(
        "version" to g.version,
        "settings" to g.settings.values.associate {
            "${it.key}" to mapOf("type" to it.type, "value" to it.number, "choices" to it.choices)
        },
    )

    /**
     * Writes health setting [settingKey] = [value]. As in Zepp, continuous heart rate also turns on heart rate
     * during activity, and a rate too slow for alerts turns the heart rate alerts off.
     */
    suspend fun setHealth(context: Context, addr: String, key: String, settingKey: Int, value: Int): Map<String, Any?> =
        withStrap(context, addr, key) { s, _ ->
            val g = readGroup(s, SettingsCodec.GROUP_HEALTH)
            val current = g[settingKey] ?: throw HelioException("the strap has no setting $settingKey")
            val writes = buildList {
                when (current.type) {
                    SettingsCodec.TYPE_BOOL -> add(SettingsCodec.boolSetting(settingKey, value != 0))
                    SettingsCodec.TYPE_ENUM -> add(SettingsCodec.enumSetting(settingKey, value))
                    else -> add(SettingsCodec.intSetting(settingKey, current.type, value) ?: throw HelioException("can't write this setting"))
                }
                if (settingKey == SettingsCodec.KEY_HR_INTERVAL) {
                    if (value == SettingsCodec.HR_CONTINUOUS && g[SettingsCodec.KEY_ACTIVITY_HR] != null) {
                        add(SettingsCodec.boolSetting(SettingsCodec.KEY_ACTIVITY_HR, true))
                    }
                    if (value != SettingsCodec.HR_CONTINUOUS && value != 1) {
                        for (k in listOf(SettingsCodec.KEY_HIGH_HR_ALERT, SettingsCodec.KEY_LOW_HR_ALERT)) {
                            if ((g[k]?.number ?: 0L) != 0L) add(SettingsCodec.enumSetting(k, 0))
                        }
                    }
                }
            }
            val reply = s.request(Endpoints.SETTINGS, SettingsCodec.write(SettingsCodec.GROUP_HEALTH, g.version, writes)) {
                it.isNotEmpty() && it.u8(0) == SettingsCodec.WRITE + 1
            }
            if (!SettingsCodec.isWriteSuccess(reply)) throw HelioException("the strap refused the setting (${reply.toHex()})")
            groupMap(readGroup(s, SettingsCodec.GROUP_HEALTH))
        }

    /** Tells the strap about its wearer, for its calories and heart rate zones. */
    suspend fun setProfile(
        context: Context, addr: String, key: String,
        birthYear: Int?, gender: String?, heightCm: Int?, weightKg: Double?,
    ): Boolean = withStrap(context, addr, key) { s, _ ->
        if (!s.services.has(Endpoints.USER_INFO)) return@withStrap false
        val profile = UserProfile(
            birthYear = birthYear,
            gender = when (gender) { "male" -> Gender.MALE; "female" -> Gender.FEMALE; null -> null; else -> Gender.UNSPECIFIED },
            heightCm = heightCm,
            weightKg = weightKg?.toFloat(),
        )
        val payload = profile.channelPayload() ?: return@withStrap false
        val r = s.request(Endpoints.USER_INFO, payload, SHORT_MS) { it.isNotEmpty() && it.u8(0) == UserProfile.SET + 1 }
        r.size >= 2 && r.u8(1) == 1
    }

    /** Today's steps, distance and calories as the strap counts them now. */
    suspend fun steps(context: Context, addr: String, key: String): Map<String, Any?>? =
        withStrap(context, addr, key) { s, _ ->
            if (!s.services.has(Endpoints.REALTIME_ACTIVITY)) return@withStrap null
            val r = s.request(Endpoints.REALTIME_ACTIVITY, RealtimeSteps.QUERY, SHORT_MS) { RealtimeSteps.parseMessage(it) != null }
            RealtimeSteps.parseMessage(r)?.let { mapOf("steps" to it.steps, "meters" to it.distanceMeters, "kcal" to it.calories) }
        }

    private suspend fun caps(s: ChannelSession): AlarmCapabilities = alarmCaps ?: run {
        val r = s.request(Endpoints.ALARMS, AlarmCodec.versionRequest, SHORT_MS) { it.isNotEmpty() && it.u8(0) == AlarmCodec.VERSION + 1 }
        (AlarmCodec.parseVersion(r) ?: throw HelioException("alarms not readable")).also { alarmCaps = it }
    }

    suspend fun alarms(context: Context, addr: String, key: String): Map<String, Any?> =
        withStrap(context, addr, key) { s, _ ->
            if (!s.services.has(Endpoints.ALARMS)) throw HelioException("the strap has no alarms")
            val caps = caps(s)
            val r = s.request(Endpoints.ALARMS, AlarmCodec.listRequest, SHORT_MS) { it.isNotEmpty() && it.u8(0) == AlarmCodec.LIST + 1 }
            val list = AlarmCodec.parseList(r, caps.titles) ?: throw HelioException("alarms not readable")
            mapOf(
                "max" to caps.maxCount, "smart" to caps.smartSupported,
                "alarms" to list.map {
                    mapOf(
                        "index" to it.index, "hour" to it.hour, "minute" to it.minute, "days" to it.days,
                        "enabled" to it.enabled, "smart" to it.smart, "title" to it.title,
                    )
                },
            )
        }

    suspend fun saveAlarm(context: Context, addr: String, key: String, a: Map<*, *>, isNew: Boolean): Boolean =
        withStrap(context, addr, key) { s, _ ->
            val caps = caps(s)
            val alarm = Alarm(
                index = (a["index"] as Number).toInt(), hour = (a["hour"] as Number).toInt(),
                minute = (a["minute"] as Number).toInt(), days = (a["days"] as Number).toInt(),
                enabled = a["enabled"] == true, smart = a["smart"] == true && caps.smartSupported,
            )
            val request = if (isNew) AlarmCodec.add(alarm, caps.titles, caps.workdaysSupported)
            else AlarmCodec.modify(alarm, caps.titles, caps.workdaysSupported)
            alarmCommand(s, request)
        }

    suspend fun deleteAlarm(context: Context, addr: String, key: String, index: Int): Boolean =
        withStrap(context, addr, key) { s, _ -> alarmCommand(s, AlarmCodec.delete(index)) }

    private suspend fun alarmCommand(s: ChannelSession, request: ByteArray): Boolean {
        val r = s.request(Endpoints.ALARMS, request, SHORT_MS) { it.isNotEmpty() && it.u8(0) == request.u8(0) + 1 }
        return AlarmCodec.isSuccess(request, r)
    }

    // ---- Live heart rate ----

    /** Starts or stops live heart rate; it keeps the link up while on. */
    /** Stops live heart rate, if it runs. */
    suspend fun liveOff(force: Boolean = false) {
        // A phone workout keeps recording it until the workout ends.
        if (recording && !force) return
        liveWanted = false
        val job = liveJob
        liveJob = null
        job?.cancel()
        lock.withLock {
            val s = session
            val g = gatt
            catching {
                if (s != null && s.services.has(Endpoints.HEART_RATE)) {
                    s.send(Endpoints.OPEN_APP, LiveHeartRate.CLOSE)
                    s.send(Endpoints.HEART_RATE, LiveHeartRate.UNSUBSCRIBE)
                } else {
                    g?.write(StrapUuids.HEART_RATE_SERVICE, StrapUuids.HR_CONTROL, LiveHeartRate.LEGACY_STOP, withResponse = true)
                }
            }
            heartRate = 0
            scheduleIdle()
        }
    }

    suspend fun live(context: Context, addr: String, key: String, on: Boolean) {
        if (!on) return liveOff()
        liveWanted = true
        try {
            startLive(context, addr, key)
        } catch (e: Exception) {
            liveWanted = false
            throw e
        }
    }

    private suspend fun startLive(context: Context, addr: String, key: String) {
        withStrap(context, addr, key) { s, g ->
            if (liveJob?.isActive == true) return@withStrap
            val channel = s.services.has(Endpoints.HEART_RATE)
            val job = SupervisorJob(sessionJob)
            liveJob = job
            val live = CoroutineScope(Dispatchers.IO + job)
            if (channel) {
                live.launch { s.messagesFor(Endpoints.HEART_RATE).collect { p -> LiveHeartRate.parsePush(p)?.let(::reading) } }
                val opened = s.request(Endpoints.OPEN_APP, LiveHeartRate.OPEN, OPEN_MS) { it.u8(0) == OPEN_REPLY }
                if (opened.size < 2 || opened.u8(1) != 0) throw HelioException("live heart rate refused")
                s.request(Endpoints.HEART_RATE, LiveHeartRate.SUBSCRIBE, SHORT_MS) { it.u8(0) == SUBSCRIBE_REPLY }
            } else {
                live.launch {
                    g.notifications.filter { it.characteristic == StrapUuids.HR_MEASUREMENT }.collect { n ->
                        if (!LiveHeartRate.measurementOffBody(n.value)) LiveHeartRate.parseMeasurement(n.value)?.let(::reading)
                    }
                }
                g.enableNotifications(StrapUuids.HEART_RATE_SERVICE, StrapUuids.HR_MEASUREMENT)
                g.write(StrapUuids.HEART_RATE_SERVICE, StrapUuids.HR_CONTROL, LiveHeartRate.LEGACY_START, withResponse = true)
            }
            live.launch {
                while (isActive) {
                    delay(LiveHeartRate.KEEP_ALIVE_MS)
                    catching {
                        if (channel) s.send(Endpoints.OPEN_APP, LiveHeartRate.KEEP_ALIVE)
                        else g.write(StrapUuids.HEART_RATE_SERVICE, StrapUuids.HR_CONTROL, LiveHeartRate.LEGACY_KEEP_ALIVE, withResponse = true)
                    }
                }
            }
        }
    }

    private fun reading(bpm: Int) {
        heartRate = bpm
        heartRateAt = System.currentTimeMillis()
        // A phone workout records the strap's heart rate as it would a chest strap's.
        if (recording) life.itsmai.app.HrSensor.Recording.heart(bpm, emptyList(), -1)
    }

    @Volatile private var recording = false

    /** A phone workout started without another strap: the Helio Strap's live heart rate records along. */
    fun startRecording(context: Context, addr: String, key: String) {
        recording = true
        scope.launch {
            // The strap may be out of reach for a while or drop the link: keep it streaming while the workout runs.
            while (recording) {
                if (liveJob?.isActive != true || gatt?.connected?.value != true) {
                    catching { live(context, addr, key, true) }.onFailure { log("workout live hr: $it") }
                }
                delay(RETRY_MS)
            }
        }
    }

    fun stopRecording() {
        if (!recording) return
        recording = false
        scope.launch { catching { liveOff(force = true) } }
    }

    /** What the workout screen shows for the strap, in the heart rate sensor's shape. */
    fun recordingSensor(): Map<String, Any?>? {
        if (!recording) return null
        val hr = heartRate.takeIf { System.currentTimeMillis() - heartRateAt < HR_STALE_MS } ?: 0
        return mapOf(
            "address" to address, "connected" to (session != null), "ready" to (session != null && liveWanted),
            "name" to "Helio Strap", "manufacturer" to "Amazfit", "battery" to (battery ?: -1), "hr" to hr,
        )
    }

    private const val RETRY_MS = 15_000L
    private const val LOG_LINES = 400
    private const val IDLE_MS = 90_000L
    private const val SHORT_MS = 5_000L
    private const val OPEN_MS = 15_000L
    private const val HR_STALE_MS = 15_000L
    private const val MTU_PUSH = 0x02
    private const val TIME_SET_REPLY = 0x06
    private const val OPEN_REPLY = 0x05
    private const val SUBSCRIBE_REPLY = 0x04
}

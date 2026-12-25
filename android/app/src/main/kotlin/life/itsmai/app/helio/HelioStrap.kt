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
import org.openstrap.protocol.firmware.DfuCommands
import org.openstrap.protocol.firmware.DfuProgress
import org.openstrap.protocol.firmware.DfuSession
import org.openstrap.protocol.services.Gender
import org.openstrap.protocol.services.HealthAlert
import org.openstrap.protocol.services.MotorVibrate
import org.openstrap.protocol.services.LiveHeartRate
import org.openstrap.protocol.services.RealtimeSteps
import org.openstrap.protocol.services.SettingsCodec
import org.openstrap.protocol.services.SettingsGroup
import org.openstrap.protocol.services.SportSession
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
        "finding" to finding,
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
        if (liveWanted || stay) return
        idle = scope.launch {
            delay(IDLE_MS)
            lock.withLock { if (!liveWanted && !stay) drop() }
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
        g.connect(refreshCache = refreshNext)
        refreshNext = false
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
        appContext = context.applicationContext
        afterAuth(g, session)
        val watchers = CoroutineScope(Dispatchers.IO + job)
        watchers.launch { watch(session) }
        watchers.launch { watchAlerts(context, session) }
        watchers.launch { watchWear(context, session) }
        watchers.launch { watchFound(session) }
        catching { readWear(context, session) }.onFailure { log("wear status: $it") }
        catching { closeLeftSport(context, session) }.onFailure { log("strap workout left open: $it") }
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
        findBuzzOn = false
        finding = false
        pulseJob?.cancel()
        pulseJob = null
        appContext?.let { setWorn(it, null) }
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

    // ---- Staying connected: health alerts and the wrist ----

    /** Set by [HelioService]: the link stays up, and the service brings it back when it drops. */
    @Volatile var stay = false
    /** True on the wrist, false off, null not known (no link, or the strap doesn't say). */
    @Volatile var worn: Boolean? = null
        private set
    @Volatile private var appContext: Context? = null

    /** The strap's own health alerts, `0D` on 0x001D (unstrap's HealthAlertNotifier). */
    private suspend fun watchAlerts(context: Context, s: ChannelSession) {
        if (!s.services.has(Endpoints.OPEN_APP)) return
        s.messagesFor(Endpoints.OPEN_APP).collect { p ->
            if (p.isEmpty() || p.u8(0) != HealthAlert.PUSH) return@collect
            val alert = HealthAlert.parse(p) ?: return@collect log("health alert unparsed: ${p.toHex()}")
            log("health alert ${alert.type} ${alert.value}")
            HelioLink.showAlert(context.applicationContext, alert)
        }
    }

    /** The strap's own buzz ending (07). */
    private suspend fun watchFound(s: ChannelSession) {
        if (!s.services.has(Endpoints.FIND_DEVICE)) return
        s.messagesFor(Endpoints.FIND_DEVICE).collect { p ->
            if (p.isNotEmpty() && p.u8(0) == FindDevice.FOUND) {
                findBuzzOn = false
                finding = false
            }
        }
    }

    /** Settings pushes carrying the wear status (DEVICE_INFORMATION key 16). */
    private suspend fun watchWear(context: Context, s: ChannelSession) {
        if (!s.services.has(Endpoints.SETTINGS)) return
        s.messagesFor(Endpoints.SETTINGS).collect { p ->
            if (SettingsCodec.replyGroup(p) == null) return@collect
            SettingsCodec.parse(p, settingsVersion)?.let(SettingsCodec::wearStatus)?.let { setWorn(context, it) }
        }
    }

    /** Asks the strap whether it is worn; its push doesn't always come (unstrap, fw 3.25), so the service asks now and then. */
    private suspend fun readWear(context: Context, s: ChannelSession) {
        if (!s.services.has(Endpoints.SETTINGS)) return
        val g = readGroup(s, SettingsCodec.GROUP_DEVICE_INFORMATION, listOf(SettingsCodec.KEY_WEAR_STATUS))
        SettingsCodec.wearStatus(g)?.let { setWorn(context, it) }
    }

    private fun setWorn(context: Context, now: Boolean?) {
        appContext = context.applicationContext
        if (now == worn) return
        worn = now
        if (now != null) log("worn: $now")
        HelioLink.wear(context.applicationContext, now)
    }

    /** The service's check: connects if needed, reads the battery and whether the strap is worn. */
    suspend fun keep(context: Context): Boolean {
        val (addr, key) = HelioLink.creds(context) ?: return false
        withStrap(context, addr, key) { s, g ->
            readBattery(g, s)
            catching { readWear(context, s) }
        }
        return true
    }

    val connectedNow: Boolean get() = session != null && gatt?.connected?.value == true

    /** The strap's own off-body reminder switch (GENERAL key 44), so it reports when it comes off. */
    suspend fun enableWearAlert(context: Context) {
        onStrap(context) { s ->
            if (!s.services.has(Endpoints.SETTINGS)) return@onStrap
            val k = SettingsCodec.KEY_WEAR_STATUS_ALERT
            val g = readGroup(s, SettingsCodec.GROUP_GENERAL, listOf(k))
            if (g[k]?.bool == true) return@onStrap
            val write = SettingsCodec.write(SettingsCodec.GROUP_GENERAL, g.version, listOf(SettingsCodec.boolSetting(k, true)))
            val ack = s.request(Endpoints.SETTINGS, write, SHORT_MS) { it.isNotEmpty() && it.u8(0) == SettingsCodec.WRITE + 1 }
            log("wear reminder on: ${SettingsCodec.isWriteSuccess(ack)}")
            readWear(context, s)
        }
    }

    // ---- Buzzes: notifications, calls (unstrap's BuzzCoordinator) ----

    /**
     * Runs [block] on the session if it is up (without waiting for a sync to let go of the lock), else connects first
     * with the stored address and key. Null when the strap isn't paired.
     */
    private suspend fun <T> onStrap(context: Context, block: suspend (ChannelSession) -> T): T? {
        val s = session
        if (s != null && gatt?.connected?.value == true) return block(s)
        val (addr, key) = HelioLink.creds(context) ?: return null
        return withStrap(context, addr, key) { s2, _ -> block(s2) }
    }

    private val buzzLock = Mutex()
    @Volatile var callHold = false
        private set
    @Volatile private var motorBusyUntil = 0L
    @Volatile private var findBuzzOn = false
    @Volatile private var pulseJob: Job? = null

    /** [buzz] without waiting, while the strap is recording a workout (the run coach). */
    fun buzzSoon(context: Context, pattern: List<Int>) {
        if (!recording) return
        scope.launch { buzz(context, pattern) }
    }

    /** Plays [pattern] (vibrate, pause, … ms); a strap without the motor module gets a short find buzz. A ringing call wins. */
    suspend fun buzz(context: Context, pattern: List<Int>) {
        if (callHold || updating) return
        onStrap(context) { s ->
            buzzLock.withLock {
                if (callHold) return@withLock
                if (s.services.has(Endpoints.MOTOR_VIBRATE)) {
                    playMotor(s, pattern)
                } else {
                    findBuzz(s)
                    delay(FindDevice.SHORT_BUZZ_MS)
                    stopFind(s)
                }
            }
        }
    }

    private suspend fun playMotor(s: ChannelSession, pattern: List<Int>) {
        val r = s.request(Endpoints.MOTOR_VIBRATE, MotorVibrate.play(pattern), SHORT_MS) { it.isNotEmpty() && it.u8(0) == MotorVibrate.SET + 1 }
        if (!MotorVibrate.isOk(r)) throw HelioException("the strap didn't buzz")
        motorBusyUntil = System.currentTimeMillis() + pattern.sum()
    }

    /** `03`, tried once more after a `06`: after a motor pattern cut one off, the strap may ignore the next (unstrap). */
    private suspend fun findBuzz(s: ChannelSession) {
        val reply = catching { s.request(Endpoints.FIND_DEVICE, FindDevice.BUZZ, BUZZ_REPLY_MS) { it.isNotEmpty() && it.u8(0) == 0x04 } }
            .getOrElse {
                stopFind(s)
                delay(BUZZ_RESET_MS)
                s.request(Endpoints.FIND_DEVICE, FindDevice.BUZZ, BUZZ_REPLY_MS) { it.isNotEmpty() && it.u8(0) == 0x04 }
            }
        if (!FindDevice.isBuzzOk(reply)) throw HelioException("the strap didn't buzz")
        findBuzzOn = true
    }

    private suspend fun stopFind(s: ChannelSession) {
        findBuzzOn = false
        s.send(Endpoints.FIND_DEVICE, FindDevice.STOP, wantReply = false)
    }

    /** Steady: find's `03` until [stopCallBuzz]. Pulsed: 600 ms on the motor once a second. */
    suspend fun startCallBuzz(context: Context, pulsed: Boolean) {
        if (updating) return
        callHold = true
        onStrap(context) { s ->
            buzzLock.withLock {
                val wait = motorBusyUntil - System.currentTimeMillis()
                if (wait > 0) delay(wait + MOTOR_SETTLE_MS)
                if (!callHold) return@withLock
                if (pulsed && s.services.has(Endpoints.MOTOR_VIBRATE)) {
                    if (findBuzzOn) {
                        stopFind(s)
                        delay(BUZZ_RESET_MS)
                    }
                    pulseJob?.cancel()
                    pulseJob = scope.launch {
                        val start = System.currentTimeMillis()
                        var n = 0L
                        while (callHold && isActive) {
                            buzzLock.withLock { if (callHold) catching { playMotor(s, CALL_PULSE) } }
                            n++
                            delay((start + n * CALL_PULSE_PERIOD_MS - System.currentTimeMillis()).coerceAtLeast(0))
                        }
                    }
                } else {
                    findBuzz(s)
                }
            }
        }
    }

    suspend fun stopCallBuzz() {
        callHold = false
        pulseJob?.cancel()
        pulseJob = null
        val s = session ?: return
        buzzLock.withLock { catching { stopFind(s) } }
    }

    // ---- Firmware ----

    /** After a firmware install the strap's GATT table changes: the next connect drops Android's cached one. */
    @Volatile private var refreshNext = false
    @Volatile var updating = false
        private set

    /** Reads what the update server needs: firmware, hardware, serial and the device information group. */
    suspend fun identify(context: Context, addr: String, key: String) = withStrap(context, addr, key) { s, _ ->
        HelioFirmware.info = catching { readGroup(s, SettingsCodec.GROUP_DEVICE_INFORMATION) }.getOrNull()
        val fw = firmware ?: throw HelioException("the strap didn't say its firmware")
        HelioFirmware.identity = Triple(fw, hardware, serial)
    }

    /** One DFU transfer of [file] as [type] (unstrap's installFirmware). The strap restarts when it applies it. */
    suspend fun flash(context: Context, addr: String, key: String, file: ByteArray, type: Int, onProgress: (DfuProgress) -> Unit) {
        withStrap(context, addr, key) { s, g ->
            if (s.services.has(Endpoints.SETTINGS)) {
                readBattery(g, s)
                val b = battery
                if (b != null && b < MIN_BATTERY && !charging) throw HelioException("charge the strap to $MIN_BATTERY % first")
            }
            if (liveJob?.isActive == true) {
                liveJob?.cancel()
                liveJob = null
                catching { s.send(Endpoints.OPEN_APP, LiveHeartRate.CLOSE) }
            }
            updating = true
            try {
                g.requestHighPriority()
                val link = GattDfuLink(g)
                if (!link.available) throw HelioException("the strap has no firmware service")
                catching { g.requestMtu(247) }.onFailure { log("dfu: mtu: $it") }
                log("dfu: ${file.size} bytes, type ${"%02x".format(type)}, att mtu ${g.mtu}")
                link.enable()
                refreshNext = true
                DfuSession(link, ::log).flash(file, type, DfuCommands.MODE_NORMAL, onProgress)
                log("dfu: installed, strap restarting")
            } finally {
                updating = false
            }
        }
        disconnect()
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
                lastPullAt = System.currentTimeMillis()
                (HelioExport.toMap(haul) + mapOf("battery" to battery)).also { HelioWatch.note(context, it) }
            } finally {
                status = "connected"
                step = ""
                progress = 0f
            }
        }

    @Volatile var lastPullAt = 0L
        private set

    /**
     * The stay-connected service's pull: the history goes to [HelioQueue] for the app and the cursors are written at
     * once. Skipped while the app's own sync waits for its commit. True when it pulled.
     */
    suspend fun backgroundPull(context: Context): Boolean {
        val (addr, key) = HelioLink.creds(context) ?: return false
        if (pendingCursors != null) return false
        var pulled: Map<String, Any?>? = null
        withStrap(context, addr, key) { s, g ->
            if (pendingCursors != null) return@withStrap
            status = "syncing"
            try {
                val cursors = PrefCursors(context.applicationContext, addr)
                val haul = HelioHistory(s, g, cursors, ::log) { what, p -> step = what; progress = p }.run()
                val data = HelioExport.toMap(haul) + mapOf("battery" to battery)
                HelioQueue.put(context, data)
                pulled = data
                cursors.commit()
                catching { HelioInflux.push(context.applicationContext, data) }.onFailure { log("influx: $it") }
                HelioWatch.note(context, data)
                readBattery(g, s)
                lastPullAt = System.currentTimeMillis()
                log("background pull: ${haul.records.size} records queued")
            } finally {
                status = "connected"
                step = ""
                progress = 0f
            }
        }
        catching { HelioWatch.check(context.applicationContext, addr) }
        pulled?.let { data ->
            val buzzNow = catching { HelioRestStress.check(context.applicationContext, data) }.getOrDefault(false)
            if (buzzNow) catching { buzz(context.applicationContext, HelioRestStress.PATTERN) }.onFailure { log("rest stress buzz: $it") }
        }
        return true
    }

    /** Moves the all-day stress cursor back a day, so the next sync reads it again. */
    fun rewindStress(context: Context, addr: String) {
        val to = System.currentTimeMillis() / 1000 - 86_400L
        PrefCursors(context.applicationContext, addr).rewind(
            listOf(HelioHistory.keyOf(org.openstrap.protocol.history.HistoryDataType.STRESS_ALL_DAY)), to,
        )
    }

    /** Flutter stored the last sync: its cursors are written. */
    fun commit() {
        pendingCursors?.commit()
        pendingCursors = null
    }

    /** The strap was forgotten: its cursors go too, so a new pairing starts fresh. */
    /** Moves the night types' cursors back [days], so the next sync reads those nights again. */
    fun rereadNights(context: Context, addr: String, days: Int = 3) {
        val to = System.currentTimeMillis() / 1000 - days * 86_400L
        PrefCursors(context.applicationContext, addr).rewind(HelioHistory.NIGHT_TYPES.map(HelioHistory::keyOf), to)
        log("history: nights rewound to ${java.time.Instant.ofEpochSecond(to)}")
    }

    fun forget(context: Context, addr: String) {
        PrefCursors(context.applicationContext, addr).forget()
    }

    /** True while Find strap buzzes: from the strap's yes until Stop, the strap's own stop or the 60 s limit. */
    @Volatile var finding = false
        private set
    private var findJob: Job? = null

    suspend fun find(context: Context, addr: String, key: String, on: Boolean): Boolean =
        withStrap(context, addr, key) { s, _ ->
            if (!s.services.has(Endpoints.FIND_DEVICE)) throw HelioException("the strap has no find")
            findJob?.cancel()
            findJob = null
            if (on) {
                val r = s.request(Endpoints.FIND_DEVICE, FindDevice.BUZZ, SHORT_MS) { it.isNotEmpty() && it.u8(0) == 0x04 }
                val ok = FindDevice.isBuzzOk(r)
                if (ok) {
                    finding = true
                    findBuzzOn = true
                    findJob = scope.launch {
                        delay(FindDevice.FIND_TIMEOUT_MS)
                        finding = false
                        catching { session?.let { stopFind(it) } }
                    }
                }
                ok
            } else {
                finding = false
                stopFind(s)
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

    /**
     * A phone workout started without another strap: the Helio Strap's live heart rate records along, and the strap
     * runs a workout session of its own for [sportType] (Zepp's sport id; null for none), as Zepp's SportShow does.
     */
    fun startRecording(context: Context, addr: String, key: String, sportType: Int? = null) {
        recording = true
        this.sportType = sportType
        sportStart = System.currentTimeMillis() / 1000
        sportOn = null
        scope.launch {
            // The strap may be out of reach for a while or drop the link: keep it streaming while the workout runs.
            while (recording) {
                if (liveJob?.isActive != true || gatt?.connected?.value != true) {
                    catching { live(context, addr, key, true) }.onFailure { log("workout live hr: $it") }
                }
                session?.let { s -> catching { startSport(s) }.onFailure { log("strap workout: $it") } }
                delay(RETRY_MS)
            }
        }
    }

    fun stopRecording() {
        if (!recording) return
        recording = false
        scope.launch {
            catching { stopSport() }.onFailure { log("strap workout stop: $it") }
            catching { liveOff(force = true) }
        }
    }

    // ---- The strap's own workout session (SportModule 0x0019, unstrap docs/protocol/04) ----

    @Volatile private var sportType: Int? = null
    @Volatile private var sportStart = 0L
    /** The session the strap's workout was started on; after a reconnect it is started again with the first start. */
    @Volatile private var sportOn: ChannelSession? = null
    @Volatile private var sportCaps: SportSession.Capabilities? = null

    private suspend fun startSport(s: ChannelSession) {
        val type = sportType ?: return
        if (sportOn === s || !s.services.has(SportSession.ENDPOINT)) return
        val v = s.request(SportSession.ENDPOINT, SportSession.versionRequest, SHORT_MS) { SportSession.isReplyTo(SportSession.versionRequest, it) }
        val caps = SportSession.parseVersion(v) ?: throw HelioException("sport module not readable (${v.toHex()})")
        sportCaps = caps
        val config = SportSession.config(type, caps)
        val c = s.request(SportSession.ENDPOINT, config, SHORT_MS) { SportSession.isReplyTo(config, it) }
        if (!SportSession.isOk(c)) throw HelioException("the strap refused the workout (${c.toHex()})")
        val elapsed = (System.currentTimeMillis() / 1000 - sportStart).coerceAtLeast(0)
        val start = SportSession.state(SportSession.State.START, sportStart, elapsed, caps)
        val r = s.request(SportSession.ENDPOINT, start, SHORT_MS) { SportSession.isReplyTo(start, it) }
        if (!SportSession.isOk(r)) throw HelioException("the strap didn't start the workout (${r.toHex()})")
        sportOn = s
        appContext?.let { openSport(it, sportStart, type) }
        log("strap workout: started, type ${SportSession.deviceSportType(type, caps)}, v${caps.version}")
        scope.launch(sessionJob ?: return) {
            s.messagesFor(SportSession.ENDPOINT).collect { p ->
                when (val push = SportSession.parsePush(p)) {
                    is SportSession.Push.Data -> push.heartRate?.let(::reading)
                    is SportSession.Push.StateChanged -> {
                        log("strap workout: the strap says ${push.state}")
                        if (push.state == SportSession.State.STOP || push.state == SportSession.State.ABANDON) {
                            appContext?.let(::closedSport)
                        }
                    }
                    else -> Unit
                }
            }
        }
    }

    private suspend fun stopSport() {
        val s = sportOn ?: return
        sportOn = null
        sportType = null
        // Out of reach or on another link now: the stop stays due and goes out on the next connection (closeLeftSport).
        if (session !== s) {
            log("strap workout: stop due on the next connection")
            return
        }
        val elapsed = (System.currentTimeMillis() / 1000 - sportStart).coerceAtLeast(0)
        val stop = SportSession.state(SportSession.State.STOP, sportStart, elapsed, sportCaps)
        val r = s.request(SportSession.ENDPOINT, stop, SHORT_MS) { SportSession.isReplyTo(stop, it) }
        if (SportSession.isOk(r)) appContext?.let(::closedSport)
        log("strap workout: stopped after $elapsed s (${r.toHex()})")
    }

    // A strap workout this app started and never stopped keeps the strap from measuring stress, HRV and blood
    // oxygen. It is kept here until the strap confirms the stop, so a dropped link or a closed app can't leave it on.
    private fun sportPrefs(c: Context) = c.applicationContext.getSharedPreferences("helio_sport", Context.MODE_PRIVATE)

    private fun openSport(c: Context, start: Long, type: Int) {
        sportPrefs(c).edit().putLong("start", start).putInt("type", type).putInt("tries", 0).apply()
    }

    private fun closedSport(c: Context) = sportPrefs(c).edit().clear().apply()

    /** On a new connection with no workout recording: stops a strap workout left open, as its own session. */
    private suspend fun closeLeftSport(context: Context, s: ChannelSession) {
        if (recording) return
        val p = sportPrefs(context)
        val start = p.getLong("start", 0L).takeIf { it > 0 } ?: return
        if (!s.services.has(SportSession.ENDPOINT)) return
        val tries = p.getInt("tries", 0) + 1
        p.edit().putInt("tries", tries).apply()
        val v = s.request(SportSession.ENDPOINT, SportSession.versionRequest, SHORT_MS) { SportSession.isReplyTo(SportSession.versionRequest, it) }
        val caps = SportSession.parseVersion(v) ?: throw HelioException("sport module not readable (${v.toHex()})")
        val config = SportSession.config(p.getInt("type", 0), caps)
        s.request(SportSession.ENDPOINT, config, SHORT_MS) { SportSession.isReplyTo(config, it) }
        val elapsed = (System.currentTimeMillis() / 1000 - start).coerceAtLeast(0)
        val stop = SportSession.state(SportSession.State.STOP, start, elapsed, caps)
        val r = s.request(SportSession.ENDPOINT, stop, SHORT_MS) { SportSession.isReplyTo(stop, it) }
        val ok = SportSession.isOk(r)
        log("strap workout left open since ${java.time.Instant.ofEpochSecond(start)}: stop ${if (ok) "done" else "refused (${r.toHex()})"}")
        if (ok || tries >= SPORT_STOP_TRIES) closedSport(context)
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
    private const val MIN_BATTERY = 30
    private const val BUZZ_REPLY_MS = 3_000L
    private const val BUZZ_RESET_MS = 300L
    private const val MOTOR_SETTLE_MS = 150L
    private val CALL_PULSE = listOf(600)
    private const val CALL_PULSE_PERIOD_MS = 1_000L
    private const val LOG_LINES = 400
    private const val IDLE_MS = 90_000L
    private const val SHORT_MS = 5_000L
    private const val SPORT_STOP_TRIES = 3
    private const val OPEN_MS = 15_000L
    private const val HR_STALE_MS = 15_000L
    private const val MTU_PUSH = 0x02
    private const val TIME_SET_REPLY = 0x06
    private const val OPEN_REPLY = 0x05
    private const val SUBSCRIBE_REPLY = 0x04
}

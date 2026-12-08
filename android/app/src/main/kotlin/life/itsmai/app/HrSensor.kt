// its mAI life: a Bluetooth heart rate sensor (chest or arm strap such as
// the Amazfit Helio Strap or an H59) over the standard GATT profiles:
// heart rate with RR intervals, energy and skin contact, battery, device
// information, and running speed and cadence or cycling cadence where the
// sensor has them. Lives outside the activity, so a recording keeps its
// sensor with the screen off.
// SPDX-License-Identifier: GPL-3.0-only
package life.itsmai.app

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import android.os.SystemClock
import java.util.UUID
import kotlin.math.abs
import kotlin.math.sqrt

@SuppressLint("MissingPermission")
object HrSensor {
    private fun uuid16(v: Int): UUID =
        UUID.fromString(String.format("0000%04x-0000-1000-8000-00805f9b34fb", v))

    val HEART_RATE: UUID = uuid16(0x180D)
    private val HR_MEASUREMENT = uuid16(0x2A37)
    private val BODY_LOCATION = uuid16(0x2A38)
    private val BATTERY = uuid16(0x180F)
    private val BATTERY_LEVEL = uuid16(0x2A19)
    private val DEVICE_INFO = uuid16(0x180A)
    private val MANUFACTURER = uuid16(0x2A29)
    private val MODEL = uuid16(0x2A24)
    private val FIRMWARE = uuid16(0x2A26)
    private val RSC = uuid16(0x1814)
    private val RSC_MEASUREMENT = uuid16(0x2A53)
    private val CSC = uuid16(0x1816)
    private val CSC_MEASUREMENT = uuid16(0x2A5B)
    private val CCCD = uuid16(0x2902)

    // Screenless bands such as the H59 (and Colmi-style rings) speak their
    // own protocol over a UART-like service: 16-byte packets, command in
    // byte 0, checksum in byte 15. The app builds and reads them in Dart;
    // here they are only passed through, plus live heart rate.
    private val BAND_SERVICE = UUID.fromString("6e40fff0-b5a3-f393-e0a9-e50e24dcca9e")
    private val BAND_WRITE = UUID.fromString("6e400002-b5a3-f393-e0a9-e50e24dcca9e")
    private val BAND_NOTIFY = UUID.fromString("6e400003-b5a3-f393-e0a9-e50e24dcca9e")

    private val main = Handler(Looper.getMainLooper())

    // ---- permissions ---------------------------------------------------

    fun permissions(): Array<String> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            arrayOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
        } else {
            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
        }

    fun allowed(context: Context) = permissions().all {
        context.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED
    }

    private fun adapter(context: Context): BluetoothAdapter? =
        (context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter

    fun enabled(context: Context) = adapter(context)?.isEnabled == true

    // ---- scanning ------------------------------------------------------

    private class Found(val name: String, val address: String, var rssi: Int, val heartRate: Boolean)

    private val found = LinkedHashMap<String, Found>()
    private var scanning: ScanCallback? = null

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) = add(result)

        override fun onBatchScanResults(results: MutableList<ScanResult>) = results.forEach(::add)

        private fun add(r: ScanResult) {
            val uuids = r.scanRecord?.serviceUuids.orEmpty()
            val name = r.scanRecord?.deviceName ?: try { r.device.name } catch (_: SecurityException) { null } ?: ""
            val hr = uuids.any { it.uuid == HEART_RATE }
            if (!hr && name.isBlank()) return
            synchronized(found) {
                val old = found[r.device.address]
                if (old != null) old.rssi = r.rssi
                else found[r.device.address] = Found(name, r.device.address, r.rssi, hr)
            }
        }
    }

    /// Looks for sensors. Heart rate sensors come first; others with a name
    /// are listed too, as some straps only show the service once connected.
    fun startScan(context: Context): Boolean {
        if (!allowed(context)) return false
        val scanner = adapter(context)?.takeIf { it.isEnabled }?.bluetoothLeScanner ?: return false
        stopScan(context)
        synchronized(found) { found.clear() }
        return try {
            val settings = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build()
            scanner.startScan(null as List<ScanFilter>?, settings, scanCallback)
            scanning = scanCallback
            true
        } catch (e: Exception) {
            false
        }
    }

    fun stopScan(context: Context) {
        if (scanning == null) return
        try { adapter(context)?.bluetoothLeScanner?.stopScan(scanCallback) } catch (_: Exception) {}
        scanning = null
    }

    fun results(): List<Map<String, Any?>> = synchronized(found) {
        found.values.map {
            mapOf("name" to it.name, "address" to it.address, "rssi" to it.rssi, "hr" to it.heartRate)
        }
    }

    // ---- connection ----------------------------------------------------

    private var gatt: BluetoothGatt? = null
    private var wanted: String? = null
    private var appContext: Context? = null
    private val queue = ArrayDeque<() -> Boolean>()
    private var busy = false

    @Volatile var address: String? = null
    @Volatile var connected = false
    @Volatile var ready = false
    @Volatile var name = ""
    @Volatile var manufacturer = ""
    @Volatile var model = ""
    @Volatile var firmware = ""
    @Volatile var bodyLocation = -1
    @Volatile var battery = -1
    @Volatile var hr = 0
    @Volatile var contact = -1 // -1 not supported, 0 no contact, 1 contact
    @Volatile var energyKj = -1
    @Volatile var lastBeatAt = 0L
    @Volatile var hasRr = false
    @Volatile var hasRsc = false
    @Volatile var hasCsc = false
    @Volatile var speed = -1.0 // m/s
    @Volatile var cadence = -1 // steps per minute
    @Volatile var strideCm = -1
    @Volatile var rscMeters = -1.0
    @Volatile var running = false
    @Volatile var bikeRpm = -1.0
    private val recentRr = ArrayDeque<Int>()

    // What the sensor offers and sends, to show on the sensor page.
    @Volatile var services: List<String> = emptyList()
    @Volatile var hrFlags = -1
    @Volatile var packets = 0
    @Volatile var rrPackets = 0
    @Volatile var batteryRead = "" // "", "ok", "failed", "none"

    // ---- band protocol ---------------------------------------------------

    @Volatile var isBand = false
    private var bandWriter: BluetoothGattCharacteristic? = null
    private val bandInbox = ArrayDeque<ByteArray>()

    /// Live heart rate from the band, asked for by the sensor page.
    @Volatile var liveRequested = false
    private var liveRunning = false
    private var lastLiveAt = 0L
    private var liveStartedAt = 0L

    private fun bandPacket(cmd: Int, vararg data: Int): ByteArray {
        val b = ByteArray(16)
        b[0] = cmd.toByte()
        data.forEachIndexed { i, v -> if (i < 14) b[i + 1] = v.toByte() }
        var sum = 0
        for (i in 0 until 15) sum += b[i].toInt() and 0xFF
        b[15] = sum.toByte()
        return b
    }

    /// Sends a 16-byte packet built by the app.
    fun bandWrite(bytes: ByteArray): Boolean {
        val g = gatt ?: return false
        val c = bandWriter ?: return false
        if (!ready) return false
        enqueue {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                g.writeCharacteristic(c, bytes, BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE) ==
                    BluetoothGatt.GATT_SUCCESS
            } else {
                @Suppress("DEPRECATION")
                c.writeType = BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
                @Suppress("DEPRECATION")
                c.value = bytes
                @Suppress("DEPRECATION")
                g.writeCharacteristic(c)
            }
        }
        return true
    }

    /// The band's packets that arrived since the last call.
    fun bandTake(): List<List<Int>> = synchronized(bandInbox) {
        val out = bandInbox.map { p -> p.map { it.toInt() and 0xFF } }
        bandInbox.clear()
        out
    }

    private fun bandReceived(b: ByteArray) {
        if (b.size < 4) return
        val cmd = u8(b, 0)
        // Live heart rate: type 1, no error, a value.
        if (cmd == 0x69 && u8(b, 1) == 1 && u8(b, 2) == 0) {
            val bpm = u8(b, 3)
            if (bpm in 25..240) {
                hr = bpm
                lastBeatAt = SystemClock.elapsedRealtime()
                lastLiveAt = lastBeatAt
                packets++
                Recording.heart(bpm, emptyList(), -1)
                Monitor.heart(bpm, emptyList())
            }
            return
        }
        if (cmd == 0x03) {
            battery = u8(b, 1)
            batteryRead = "ok"
        }
        synchronized(bandInbox) {
            bandInbox.addLast(b.copyOf())
            while (bandInbox.size > 4000) bandInbox.removeFirst()
        }
    }

    private val liveTick = object : Runnable {
        override fun run() {
            main.postDelayed(this, 5000)
            if (!isBand || !ready || bandWriter == null) return
            val wanted = liveRequested || Recording.active || Monitor.active
            val now = SystemClock.elapsedRealtime()
            if (wanted) {
                // Start again when the band went quiet, else keep it going.
                if (!liveRunning || now - lastLiveAt > 20_000 && now - liveStartedAt > 20_000) {
                    bandWrite(bandPacket(0x69, 1, 1))
                    liveRunning = true
                    liveStartedAt = now
                } else {
                    bandWrite(bandPacket(0x69, 1, 3))
                }
            } else if (liveRunning) {
                bandWrite(bandPacket(0x6A, 1, 0, 0))
                liveRunning = false
            }
        }
    }

    init {
        main.postDelayed(liveTick, 5000)
    }

    fun connect(context: Context, target: String) {
        appContext = context.applicationContext
        if (wanted == target && gatt != null) return
        disconnect()
        wanted = target
        address = target
        services = emptyList()
        hrFlags = -1
        packets = 0
        rrPackets = 0
        batteryRead = ""
        isBand = false
        bandWriter = null
        liveRunning = false
        synchronized(bandInbox) { bandInbox.clear() }
        hasRr = false
        hasRsc = false
        hasCsc = false
        battery = -1
        energyKj = -1
        open(false)
    }

    private fun open(auto: Boolean) {
        val context = appContext ?: return
        val target = wanted ?: return
        if (!allowed(context)) return
        val device: BluetoothDevice = try {
            adapter(context)?.getRemoteDevice(target)
        } catch (_: Exception) {
            null
        } ?: return
        gatt = try {
            device.connectGatt(context, auto, callback, BluetoothDevice.TRANSPORT_LE)
        } catch (e: Exception) {
            null
        }
    }

    /// Lets go of the sensor unless a recording or all-day monitoring still
    /// uses it.
    fun release() {
        if (!Recording.active && !Monitor.active) disconnect()
    }

    fun disconnect() {
        wanted = null
        try { gatt?.disconnect() } catch (_: Exception) {}
        try { gatt?.close() } catch (_: Exception) {}
        gatt = null
        connected = false
        ready = false
        synchronized(queue) { queue.clear(); busy = false }
        hr = 0
        contact = -1
        speed = -1.0
        cadence = -1
        bikeRpm = -1.0
        synchronized(recentRr) { recentRr.clear() }
    }

    private fun enqueue(op: () -> Boolean) {
        synchronized(queue) { queue.addLast(op) }
        next(false)
    }

    private fun next(done: Boolean) {
        val op = synchronized(queue) {
            if (done) busy = false
            if (busy) return
            val op = queue.removeFirstOrNull() ?: return
            busy = true
            op
        }
        // An operation that could not start is skipped.
        if (!try { op() } catch (_: Exception) { false }) next(true)
    }

    private val callback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(g: BluetoothGatt, status: Int, newState: Int) {
            if (newState == BluetoothProfile.STATE_CONNECTED) {
                connected = true
                name = try { g.device.name ?: name } catch (_: SecurityException) { name }
                // A workout wants every beat at once; all-day monitoring
                // spares the battery.
                g.requestConnectionPriority(
                    if (Recording.active) BluetoothGatt.CONNECTION_PRIORITY_HIGH
                    else BluetoothGatt.CONNECTION_PRIORITY_LOW_POWER,
                )
                main.postDelayed({ try { g.discoverServices() } catch (_: Exception) {} }, 300)
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                connected = false
                ready = false
                hr = 0
                synchronized(queue) { queue.clear(); busy = false }
                try { g.close() } catch (_: Exception) {}
                if (gatt == g) gatt = null
                // Out of reach or the strap took a break: reconnect as soon
                // as it is back, for as long as it is wanted.
                if (wanted != null) main.postDelayed({ if (wanted != null && gatt == null) open(true) }, 1500)
            }
        }

        override fun onServicesDiscovered(g: BluetoothGatt, status: Int) {
            val services = g.services.associateBy { it.uuid }
            this@HrSensor.services = g.services.map { s ->
                val u = s.uuid.toString()
                if (u.endsWith("-0000-1000-8000-00805f9b34fb")) "0x" + u.substring(4, 8).uppercase() else u
            }
            batteryRead = if (services[BATTERY]?.getCharacteristic(BATTERY_LEVEL) == null) "none" else ""
            fun ch(service: UUID, c: UUID) = services[service]?.getCharacteristic(c)
            for (c in listOf(MANUFACTURER, MODEL, FIRMWARE)) {
                ch(DEVICE_INFO, c)?.let { x -> enqueue { g.readCharacteristic(x) } }
            }
            ch(HEART_RATE, BODY_LOCATION)?.let { x -> enqueue { g.readCharacteristic(x) } }
            ch(BATTERY, BATTERY_LEVEL)?.let { x ->
                enqueue { g.readCharacteristic(x) }
                if (x.properties and BluetoothGattCharacteristic.PROPERTY_NOTIFY != 0) notify(g, x)
            }
            ch(HEART_RATE, HR_MEASUREMENT)?.let { notify(g, it) }
            ch(RSC, RSC_MEASUREMENT)?.let { hasRsc = true; notify(g, it) }
            ch(CSC, CSC_MEASUREMENT)?.let { hasCsc = true; notify(g, it) }
            ch(BAND_SERVICE, BAND_NOTIFY)?.let {
                isBand = true
                bandWriter = ch(BAND_SERVICE, BAND_WRITE)
                notify(g, it)
            }
            enqueue { ready = true; false }
        }

        override fun onCharacteristicRead(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray, status: Int) {
            if (c.uuid == BATTERY_LEVEL) batteryRead = if (status == BluetoothGatt.GATT_SUCCESS) "ok" else "failed"
            if (status == BluetoothGatt.GATT_SUCCESS) handle(c.uuid, value)
            next(true)
        }

        @Deprecated("Deprecated in Android 13")
        override fun onCharacteristicRead(g: BluetoothGatt, c: BluetoothGattCharacteristic, status: Int) {
            if (c.uuid == BATTERY_LEVEL) batteryRead = if (status == BluetoothGatt.GATT_SUCCESS) "ok" else "failed"
            @Suppress("DEPRECATION")
            if (status == BluetoothGatt.GATT_SUCCESS) handle(c.uuid, c.value ?: ByteArray(0))
            next(true)
        }

        override fun onCharacteristicWrite(g: BluetoothGatt, c: BluetoothGattCharacteristic, status: Int) {
            next(true)
        }

        override fun onDescriptorWrite(g: BluetoothGatt, d: BluetoothGattDescriptor, status: Int) {
            next(true)
        }

        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray) {
            handle(c.uuid, value)
        }

        @Deprecated("Deprecated in Android 13")
        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic) {
            @Suppress("DEPRECATION")
            handle(c.uuid, c.value ?: ByteArray(0))
        }
    }

    private fun notify(g: BluetoothGatt, c: BluetoothGattCharacteristic) {
        val d = c.getDescriptor(CCCD) ?: return
        enqueue {
            g.setCharacteristicNotification(c, true)
            val value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                g.writeDescriptor(d, value) == BluetoothGatt.GATT_SUCCESS
            } else {
                @Suppress("DEPRECATION")
                d.value = value
                @Suppress("DEPRECATION")
                g.writeDescriptor(d)
            }
        }
    }

    private fun u8(b: ByteArray, i: Int) = b[i].toInt() and 0xFF
    private fun u16(b: ByteArray, i: Int) = u8(b, i) or (u8(b, i + 1) shl 8)
    private fun u32(b: ByteArray, i: Int) = u16(b, i).toLong() or (u16(b, i + 2).toLong() shl 16)

    private fun handle(uuid: UUID, b: ByteArray) {
        try {
            when (uuid) {
                HR_MEASUREMENT -> heartRate(b)
                BATTERY_LEVEL -> if (b.isNotEmpty()) battery = u8(b, 0)
                BODY_LOCATION -> if (b.isNotEmpty()) bodyLocation = u8(b, 0)
                MANUFACTURER -> manufacturer = String(b).trim()
                MODEL -> model = String(b).trim()
                FIRMWARE -> firmware = String(b).trim()
                RSC_MEASUREMENT -> runningSpeed(b)
                BAND_NOTIFY -> bandReceived(b)
                CSC_MEASUREMENT -> cycling(b)
            }
        } catch (_: IndexOutOfBoundsException) {
            // A short packet: ignore it.
        }
    }

    /// Heart Rate Measurement: flags, rate (8 or 16 bit), energy expended
    /// (kJ) and RR intervals in 1/1024 s.
    private fun heartRate(b: ByteArray) {
        val flags = u8(b, 0)
        hrFlags = flags
        packets++
        if (flags and 0x10 != 0 && b.size > 3) rrPackets++
        var i = 1
        val bpm = if (flags and 0x01 != 0) u16(b, i).also { i += 2 } else u8(b, i).also { i += 1 }
        contact = if (flags and 0x04 != 0) (if (flags and 0x02 != 0) 1 else 0) else -1
        if (flags and 0x08 != 0) {
            energyKj = u16(b, i)
            i += 2
        }
        val rr = ArrayList<Int>()
        if (flags and 0x10 != 0) {
            while (i + 1 < b.size) {
                rr.add(u16(b, i) * 1000 / 1024)
                i += 2
            }
        }
        if (contact == 0 && bpm == 0) return
        hr = bpm
        lastBeatAt = SystemClock.elapsedRealtime()
        if (rr.isNotEmpty()) {
            hasRr = true
            synchronized(recentRr) {
                recentRr.addAll(rr)
                while (recentRr.size > 60) recentRr.removeFirst()
            }
        }
        Recording.heart(bpm, rr, energyKj)
        if (contact != 0) Monitor.heart(bpm, rr)
    }

    /// RSC Measurement: speed (1/256 m/s), cadence (/min), stride length
    /// (cm) and total distance (1/10 m).
    private fun runningSpeed(b: ByteArray) {
        val flags = u8(b, 0)
        speed = u16(b, 1) / 256.0
        cadence = u8(b, 3)
        var i = 4
        if (flags and 0x01 != 0) {
            strideCm = u16(b, i)
            i += 2
        }
        if (flags and 0x02 != 0) {
            rscMeters = u32(b, i) / 10.0
        }
        running = flags and 0x04 != 0
        Recording.rsc(speed, cadence, rscMeters)
    }

    private var lastCrank = -1L
    private var lastCrankTime = -1

    /// CSC Measurement: only the crank part, for the pedal cadence.
    private fun cycling(b: ByteArray) {
        val flags = u8(b, 0)
        var i = 1
        if (flags and 0x01 != 0) i += 6
        if (flags and 0x02 == 0) return
        val revs = u16(b, i).toLong()
        val time = u16(b, i + 2)
        if (lastCrank >= 0) {
            val dr = (revs - lastCrank + 65536) % 65536
            val dt = (time - lastCrankTime + 65536) % 65536
            if (dt > 0) {
                bikeRpm = dr * 60.0 * 1024 / dt
                Recording.bike(bikeRpm)
            }
        }
        lastCrank = revs
        lastCrankTime = time
    }

    /// RMSSD of the last minute of beats, in ms; beats more than 25 % off
    /// their neighbour are left out as artefacts.
    fun rmssd(): Double? {
        val rr = synchronized(recentRr) { recentRr.toList() }
        if (rr.size < 10) return null
        var sum = 0.0
        var n = 0
        for (k in 1 until rr.size) {
            val a = rr[k - 1]
            val b = rr[k]
            if (a !in 300..2000 || b !in 300..2000) continue
            if (abs(b - a) > a * 0.25) continue
            sum += (b - a).toDouble() * (b - a)
            n++
        }
        return if (n < 5) null else sqrt(sum / n)
    }

    fun state(): Map<String, Any?> = mapOf(
        "address" to address,
        "connected" to connected,
        "ready" to ready,
        "name" to name,
        "manufacturer" to manufacturer,
        "model" to model,
        "firmware" to firmware,
        "location" to bodyLocation,
        "battery" to battery,
        // A rate older than five seconds is stale.
        "hr" to if (SystemClock.elapsedRealtime() - lastBeatAt < 5000) hr else 0,
        "contact" to contact,
        "energy" to energyKj,
        "rr" to hasRr,
        "rmssd" to rmssd(),
        "rsc" to hasRsc,
        "speed" to speed,
        "cadence" to cadence,
        "stride" to strideCm,
        "rscMeters" to rscMeters,
        "csc" to hasCsc,
        "bikeRpm" to bikeRpm,
        "services" to services,
        "hrFlags" to hrFlags,
        "packets" to packets,
        "rrPackets" to rrPackets,
        "batteryRead" to batteryRead,
        "band" to isBand,
    )

    /// What the sensor sends during a recording, by seconds since its start:
    /// heart rate once a second, every RR interval, speed and cadence.
    object Recording {
        @Volatile var active = false
        private var startedAt = 0L
        private var energyTotal = 0
        private var energyLast = -1
        private var lastHr = -10.0
        private var lastRsc = -10.0
        private var lastBike = -10.0
        private var rscBase = -1.0
        private var rscLast = -1.0
        private val hrPoints = ArrayList<DoubleArray>()
        private val rrPoints = ArrayList<DoubleArray>()
        private val speedPoints = ArrayList<DoubleArray>()
        private val cadencePoints = ArrayList<DoubleArray>()
        private val bikePoints = ArrayList<DoubleArray>()
        private const val MAX = 40000

        fun start(at: Long) = synchronized(this) {
            active = true
            startedAt = at
            energyTotal = 0
            energyLast = -1
            lastHr = -10.0
            lastRsc = -10.0
            lastBike = -10.0
            rscBase = -1.0
            rscLast = -1.0
            listOf(hrPoints, rrPoints, speedPoints, cadencePoints, bikePoints).forEach { it.clear() }
        }

        fun stop() {
            active = false
        }

        private fun now() = (SystemClock.elapsedRealtime() - startedAt) / 1000.0

        private fun add(list: ArrayList<DoubleArray>, t: Double, v: Double) {
            if (list.size < MAX) list.add(doubleArrayOf(t, v))
        }

        fun heart(bpm: Int, rr: List<Int>, energy: Int) = synchronized(this) {
            if (!active) return
            val t = now()
            if (t - lastHr >= 1.0) {
                add(hrPoints, t, bpm.toDouble())
                lastHr = t
            }
            // RR intervals end at the notification; spread them back.
            var back = 0.0
            for (k in rr.indices.reversed()) {
                add(rrPoints, t - back / 1000.0, rr[k].toDouble())
                back += rr[k]
            }
            // The sensor's counter runs from its own reset; count what it
            // adds, and start again where it wraps or is reset.
            if (energy >= 0) {
                if (energyLast >= 0) energyTotal += if (energy >= energyLast) energy - energyLast else energy
                energyLast = energy
            }
        }

        fun rsc(speed: Double, cadence: Int, meters: Double) = synchronized(this) {
            if (!active) return
            val t = now()
            if (meters >= 0) {
                if (rscBase < 0) rscBase = meters
                rscLast = meters
            }
            if (t - lastRsc < 1.0) return
            add(speedPoints, t, speed)
            add(cadencePoints, t, cadence.toDouble())
            lastRsc = t
        }

        fun bike(rpm: Double) = synchronized(this) {
            if (!active) return
            val t = now()
            if (t - lastBike < 1.0) return
            add(bikePoints, t, rpm)
            lastBike = t
        }

        fun result(): Map<String, Any?> = synchronized(this) {
            // RR points can be out of order where notifications overlap.
            rrPoints.sortBy { it[0] }
            fun flat(l: List<DoubleArray>) = l.map { listOf(it[0], it[1]) }
            mapOf(
                "hr" to flat(hrPoints),
                "rr" to flat(rrPoints),
                "speed" to flat(speedPoints),
                "cadence" to flat(cadencePoints),
                "bikeCadence" to flat(bikePoints),
                "energyKj" to if (energyLast >= 0) energyTotal else null,
                "rscMeters" to if (rscBase >= 0) rscLast - rscBase else null,
            )
        }
    }
}

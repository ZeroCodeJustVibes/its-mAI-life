// Adapted from unstrap (github.com/sayed0am/unstrap, MIT): app/src/main/kotlin/org/openstrap/app/ble/GattStrapLink.kt.
package life.itsmai.app.helio

import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.map
import org.openstrap.protocol.StrapLink
import org.openstrap.protocol.firmware.DfuLink
import java.util.UUID

/** Helio Strap GATT layout (unstrap docs/protocol/01 §1.1). */
object StrapUuids {
    private fun huami(id: Int): UUID = UUID.fromString("0000%04x-0000-3512-2118-0009af100700".format(id))
    private fun sig(id: Int): UUID = UUID.fromString("0000%04x-0000-1000-8000-00805f9b34fb".format(id))

    val MAIN_SERVICE: UUID = sig(0xFEE0)
    val CHANNEL_CONTROL: UUID = huami(0x0016)
    val CHANNEL_DATA: UUID = huami(0x0017)
    val HISTORY_CONTROL: UUID = huami(0x0004)
    val HISTORY_DATA: UUID = huami(0x0005)
    val BATTERY: UUID = huami(0x0006)
    val CURRENT_TIME: UUID = sig(0x2A2B)

    val DEVICE_INFO_SERVICE: UUID = sig(0x180A)
    val SOFTWARE_REVISION: UUID = sig(0x2A28)
    val HARDWARE_REVISION: UUID = sig(0x2A27)
    val SERIAL_NUMBER: UUID = sig(0x2A25)

    val HEART_RATE_SERVICE: UUID = sig(0x180D)
    val HR_MEASUREMENT: UUID = sig(0x2A37)
    val HR_CONTROL: UUID = sig(0x2A39)

    val DFU_SERVICE: UUID = huami(0x1530)
    val DFU_CONTROL: UUID = huami(0x1531)
    val DFU_DATA: UUID = huami(0x1532)
}

/** [GattClient] as the firmware transfer's [DfuLink]: commands and replies on 1531, data on 1532. */
class GattDfuLink(private val gatt: GattClient) : DfuLink {
    override val payloadMtu: Int get() = gatt.mtu - 3

    override suspend fun writeCommand(data: ByteArray) =
        gatt.write(StrapUuids.DFU_SERVICE, StrapUuids.DFU_CONTROL, data, withResponse = true)

    override suspend fun writeData(data: ByteArray) =
        gatt.write(StrapUuids.DFU_SERVICE, StrapUuids.DFU_DATA, data, withResponse = false)

    override val replies: Flow<ByteArray> =
        gatt.notifications.filter { it.characteristic == StrapUuids.DFU_CONTROL }.map { it.value }

    val available: Boolean
        get() = gatt.hasCharacteristic(StrapUuids.DFU_SERVICE, StrapUuids.DFU_CONTROL) &&
            gatt.hasCharacteristic(StrapUuids.DFU_SERVICE, StrapUuids.DFU_DATA)

    suspend fun enable() = gatt.enableNotifications(StrapUuids.DFU_SERVICE, StrapUuids.DFU_CONTROL)
}

/** [GattClient] as the protocol module's [StrapLink]. */
class GattStrapLink(private val gatt: GattClient) : StrapLink {
    override var payloadMtu: Int = 20

    override suspend fun writeControl(data: ByteArray) =
        gatt.write(StrapUuids.MAIN_SERVICE, StrapUuids.CHANNEL_CONTROL, data)

    override suspend fun writeData(data: ByteArray) =
        gatt.write(StrapUuids.MAIN_SERVICE, StrapUuids.CHANNEL_DATA, data)

    override val controlNotifications: Flow<ByteArray> =
        gatt.notifications.filter { it.characteristic == StrapUuids.CHANNEL_CONTROL }.map { it.value }

    override val dataNotifications: Flow<ByteArray> =
        gatt.notifications.filter { it.characteristic == StrapUuids.CHANNEL_DATA }.map { it.value }

    suspend fun enableChannelNotifications() {
        gatt.enableNotifications(StrapUuids.MAIN_SERVICE, StrapUuids.CHANNEL_CONTROL)
        gatt.enableNotifications(StrapUuids.MAIN_SERVICE, StrapUuids.CHANNEL_DATA)
    }
}

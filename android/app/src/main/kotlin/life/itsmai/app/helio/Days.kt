// Adapted from unstrap (github.com/sayed0am/unstrap, MIT): the day helpers the cursors use.
package life.itsmai.app.helio

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

internal object Days {
    fun date(epoch: Long, zone: ZoneId): LocalDate = Instant.ofEpochSecond(epoch).atZone(zone).toLocalDate()

    /** The local midnight that starts the day [epoch] falls in. */
    fun start(epoch: Long, zone: ZoneId): Long = date(epoch, zone).atStartOfDay(zone).toEpochSecond()
}

/** Where each history type's sync cursor is kept. */
internal interface SyncCursors {
    suspend fun get(key: String): Long?

    suspend fun set(key: String, epochSeconds: Long)
}

// its mAI life: the phone's notifications and calls, buzzed on the Helio Strap. The strap has no notification
// module; as unstrap (github.com/sayed0am/unstrap, MIT) does, notifications play a motor pattern and a ringing call
// buzzes until answered. Follows the phone: nothing Do Not Disturb or a silent channel holds back, nothing in quiet
// hours, nothing from muted apps.
// SPDX-License-Identifier: GPL-3.0-only
package life.itsmai.app.helio

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import android.os.SystemClock
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import androidx.core.app.NotificationManagerCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.openstrap.protocol.catching

object HelioAlerts {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val ringSources = mutableSetOf<String>()
    private var ringing: Job? = null
    @Volatile private var lastBuzz = 0L
    @Volatile private var callNoticeAt = 0L

    const val SOURCE_AUDIO = "audio"

    fun hasAccess(c: Context): Boolean = NotificationManagerCompat.getEnabledListenerPackages(c).contains(c.packageName)

    private fun paired(c: Context) = HelioLink.creds(c) != null

    // ---- Calls ----

    fun ringStarted(c: Context, source: String) {
        if (!paired(c) || !HelioLink.bool(c, "calls")) return
        val first = synchronized(ringSources) { ringSources.add(source) && ringSources.size == 1 }
        if (first) startRinging(c.applicationContext)
    }

    fun ringEnded(source: String) {
        val last = synchronized(ringSources) { ringSources.remove(source) && ringSources.isEmpty() }
        if (last) stopRinging()
    }

    fun endAllRinging() {
        val any = synchronized(ringSources) { ringSources.isNotEmpty().also { ringSources.clear() } }
        if (any || ringing != null) stopRinging()
    }

    private fun startRinging(c: Context) {
        if (ringing?.isActive == true) return
        ringing = scope.launch {
            if (HelioLink.bool(c, "quietCalls") && HelioLink.quietNow(c)) return@launch
            HelioStrap.log("call ringing: buzz")
            catching { HelioStrap.startCallBuzz(c, HelioLink.string(c, "callStyle") == "pulsed") }
                .onFailure { HelioStrap.log("call buzz failed: $it"); return@launch }
            val length = HelioLink.int(c, "callLength") * 1000L
            if (length in 1 until MAX_RING_MS) {
                delay(length)
                catching { HelioStrap.stopCallBuzz() }
                delay(MAX_RING_MS - length)
            } else {
                delay(MAX_RING_MS)
            }
            // A missed call can end without a state change reaching the app: don't leave the strap buzzing.
            synchronized(ringSources) { ringSources.clear() }
            catching { HelioStrap.stopCallBuzz() }
        }
    }

    private fun stopRinging() {
        ringing?.cancel()
        ringing = null
        scope.launch { catching { HelioStrap.stopCallBuzz() } }
    }

    // ---- Notifications ----

    fun onNotification(c: Context, sbn: StatusBarNotification, ranking: NotificationListenerService.Ranking?, update: Boolean) {
        if (!paired(c)) return
        val now = SystemClock.elapsedRealtime()
        val n = sbn.notification
        @SuppressLint("InlinedApi")
        val callType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) n.extras.getInt(Notification.EXTRA_CALL_TYPE, 0) else 0
        // A call notification never plays a pattern: it would cut off the call's buzz that follows.
        if (n.category == Notification.CATEGORY_CALL || callType != 0) {
            callNoticeAt = now
            if (isIncomingCall(n, callType) && ranking?.matchesInterruptionFilter() != false) ringStarted(c, sbn.key) else ringEnded(sbn.key)
            return
        }
        if (HelioStrap.callHold || now - callNoticeAt < CALL_NOTICE_HOLD_MS) return
        if (!HelioLink.bool(c, "notify") || !shouldBuzz(c, sbn, ranking, update)) return
        HelioLink.noteApp(c, sbn.packageName)
        if (sbn.packageName in HelioLink.muted(c) || HelioLink.quietNow(c)) return
        synchronized(this) {
            if (now - lastBuzz < MIN_GAP_MS) return
            lastBuzz = now
        }
        val pattern = HelioLink.pattern(c)
        scope.launch { catching { HelioStrap.buzz(c, pattern) }.onFailure { HelioStrap.log("notification buzz: $it") } }
    }

    fun onNotificationRemoved(key: String) = ringEnded(key)

    @SuppressLint("InlinedApi")
    private fun isIncomingCall(n: Notification, callType: Int): Boolean = when {
        callType != 0 -> callType == Notification.CallStyle.CALL_TYPE_INCOMING
        else -> n.category == Notification.CATEGORY_CALL && n.fullScreenIntent != null
    }

    private fun shouldBuzz(c: Context, sbn: StatusBarNotification, ranking: NotificationListenerService.Ranking?, update: Boolean): Boolean {
        val n = sbn.notification
        if (sbn.packageName == c.packageName || sbn.isOngoing) return false
        if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return false
        if (update && n.flags and Notification.FLAG_ONLY_ALERT_ONCE != 0) return false
        if (ranking != null) {
            if (!ranking.matchesInterruptionFilter()) return false
            if (ranking.importance < NotificationManager.IMPORTANCE_DEFAULT) return false
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && ranking.isSuspended) return false
        }
        return true
    }

    private const val MAX_RING_MS = 60_000L
    private const val CALL_NOTICE_HOLD_MS = 3_000L
    /** A burst of notifications (a group chat) buzzes once. */
    private const val MIN_GAP_MS = 5_000L
}

/** Hands every posted notification to [HelioAlerts]. Enabled by the user in Android's notification access. */
class HelioNotificationListener : NotificationListenerService() {
    private val seen = HashSet<String>()

    override fun onListenerConnected() {
        // Android binds the listener at boot or after the app was stopped: bring the link back if it should stay.
        HelioService.startIfWanted(applicationContext)
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        val ranking = Ranking().takeIf { currentRanking?.getRanking(sbn.key, it) == true }
        val update = synchronized(seen) { !seen.add(sbn.key) }
        runCatching { HelioAlerts.onNotification(applicationContext, sbn, ranking, update) }
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification) {
        synchronized(seen) { seen.remove(sbn.key) }
        HelioAlerts.onNotificationRemoved(sbn.key)
    }
}

// its mAI life: keeps the Helio Strap connected in the background, so its health alerts and off-wrist state reach
// the phone and buzzes go out at once, and pulls the history every few minutes (see HelioWatch). Reconnects when the strap comes back in range, and listens for the phone
// ringing (audio mode) as one more sign of a call.
// SPDX-License-Identifier: GPL-3.0-only
package life.itsmai.app.helio

import android.app.NotificationManager
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioManager
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import life.itsmai.app.R
import org.openstrap.protocol.catching

class HelioService : Service() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var loop: Job? = null
    private var modeListener: Any? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP || !wanted(this)) {
            stop()
            return START_NOT_STICKY
        }
        HelioLink.channels(this)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                startForeground(NOTIFICATION_ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
            } else {
                startForeground(NOTIFICATION_ID, notification())
            }
        } catch (e: Exception) {
            HelioStrap.log("stay connected: not started ($e)")
            stopSelf()
            return START_NOT_STICKY
        }
        running = true
        HelioStrap.stay = true
        listenForRinging()
        if (loop?.isActive != true) loop = scope.launch { keepLoop() }
        return START_STICKY
    }

    private suspend fun keepLoop() {
        var wait = FIRST_RETRY_MS
        var lastCheck = 0L
        while (scope.isActive) {
            val due = !HelioStrap.connectedNow || System.currentTimeMillis() - lastCheck > CHECK_MS
            if (due) {
                val ok = catching { HelioStrap.keep(applicationContext) }
                    .onFailure { HelioStrap.log("stay connected: $it") }
                    .getOrDefault(false)
                if (ok) {
                    lastCheck = System.currentTimeMillis()
                    wait = FIRST_RETRY_MS
                } else {
                    wait = (wait * 2).coerceAtMost(MAX_RETRY_MS)
                }
                refresh()
            }
            val every = HelioLink.int(applicationContext, "pullEvery") * 60_000L
            if (every > 0 && HelioStrap.connectedNow && System.currentTimeMillis() - HelioStrap.lastPullAt >= every) {
                catching { HelioStrap.backgroundPull(applicationContext) }
                    .onFailure { HelioStrap.log("background pull: $it") }
                refresh()
            }
            delay(if (HelioStrap.connectedNow) TICK_MS else wait)
        }
    }

    private fun listenForRinging() {
        if (modeListener != null || Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        val am = getSystemService(AudioManager::class.java)
        val l = AudioManager.OnModeChangedListener { mode ->
            when (mode) {
                AudioManager.MODE_RINGTONE -> HelioAlerts.ringStarted(applicationContext, HelioAlerts.SOURCE_AUDIO)
                AudioManager.MODE_IN_CALL, AudioManager.MODE_IN_COMMUNICATION -> HelioAlerts.endAllRinging()
                else -> HelioAlerts.ringEnded(HelioAlerts.SOURCE_AUDIO)
            }
        }
        runCatching { am.addOnModeChangedListener(mainExecutor, l) }.onSuccess { modeListener = l }
    }

    private fun refresh() = runCatching {
        getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, notification())
    }

    private fun notification() = NotificationCompat.Builder(this, HelioLink.CH_LINK)
        .setSmallIcon(R.drawable.ic_stat_notify)
        .setContentTitle(HelioLink.text(this, "link_title"))
        .setContentText(
            if (HelioStrap.connectedNow) {
                val every = HelioLink.int(this, "pullEvery")
                listOfNotNull(
                    HelioLink.text(this, "link_on"),
                    HelioStrap.battery?.let { "$it %" },
                    HelioStrap.lastPullAt.takeIf { it > 0 }?.let {
                        HelioLink.text(this, "link_pulled").replace("{t}", android.text.format.DateFormat.getTimeFormat(this).format(java.util.Date(it)))
                    },
                    every.takeIf { it > 0 }?.let { HelioLink.text(this, "link_every").replace("{n}", "$it") },
                ).joinToString(" · ")
            } else {
                HelioLink.text(this, "link_off")
            },
        )
        .setOngoing(true)
        .setSilent(true)
        .setContentIntent(HelioLink.openApp(this, NOTIFICATION_ID))
        .build()

    private fun stop() {
        running = false
        HelioStrap.stay = false
        loop?.cancel()
        loop = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        running = false
        HelioStrap.stay = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (modeListener as? AudioManager.OnModeChangedListener)?.let {
                runCatching { getSystemService(AudioManager::class.java).removeOnModeChangedListener(it) }
            }
        }
        scope.cancel()
        super.onDestroy()
    }

    companion object {
        @Volatile var running = false
            private set
        const val ACTION_STOP = "life.itsmai.app.helio.STOP"
        private const val NOTIFICATION_ID = 7100
        private const val TICK_MS = 30_000L
        private const val CHECK_MS = 5 * 60_000L
        private const val FIRST_RETRY_MS = 30_000L
        private const val MAX_RETRY_MS = 5 * 60_000L

        fun wanted(c: Context) = HelioLink.bool(c, "stay") && HelioLink.creds(c) != null

        fun startIfWanted(c: Context) {
            if (running || !wanted(c)) return
            runCatching { c.startForegroundService(Intent(c, HelioService::class.java)) }
                .onFailure { HelioStrap.log("stay connected: can't start now ($it)") }
        }

        fun stop(c: Context) {
            if (!running) return
            runCatching { c.startService(Intent(c, HelioService::class.java).setAction(ACTION_STOP)) }
        }
    }
}

/** Brings the link back after a restart or an app update. */
class HelioBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED || intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            HelioService.startIfWanted(context.applicationContext)
        }
    }
}

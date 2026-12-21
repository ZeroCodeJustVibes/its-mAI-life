// its mAI life: alerts chosen during a workout: heart rate above or below a
// bound, every so many metres or minutes, pace faster or slower than a
// bound. Checked once a second with the screen off; the phone and the Helio
// Strap vibrate as the run coach does.
// SPDX-License-Identifier: GPL-3.0-only
package life.itsmai.app

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock

object WorkoutAlerts {
    /// Every so many metres: two medium; every so many minutes: long, short.
    val DISTANCE = longArrayOf(300, 150, 300)
    val TIME = longArrayOf(500, 150, 150)

    private var hrAbove = 0
    private var hrBelow = 0
    private var everyMeters = 0
    private var everySeconds = 0
    private var paceFaster = 0 // s/km
    private var paceSlower = 0 // s/km

    private var appContext: Context? = null
    private val handler = Handler(Looper.getMainLooper())
    private var nextMeters = 0.0
    private var nextSeconds = 0L
    private var ticking = false

    /// One watch per bound: out of it since when, alerted when last.
    private class Watch(val delayMs: Long) {
        var since = 0L
        var lastAlert = 0L
        var alerted = false

        /// Whether to vibrate now, with [out] whether the value is out of bounds.
        fun check(out: Boolean, now: Long, context: Context, edge: Boolean = false): Boolean {
            // Back within the bound but still on its edge: not "back in" yet (hysteresis).
            if (!out && edge && alerted) return false
            if (!out) {
                if (alerted) RunCoach.vibrate(context, RunCoach.BACK_IN)
                since = 0
                alerted = false
                return false
            }
            if (since == 0L) since = now
            if (now - since < delayMs) return false
            if (alerted && now - lastAlert < 30_000L) return false
            alerted = true
            lastAlert = now
            return true
        }

        fun reset() {
            since = 0
            alerted = false
        }
    }

    private val high = Watch(10_000)
    private val low = Watch(20_000)
    private val fast = Watch(15_000)
    private val slow = Watch(15_000)

    /// The last minute's distance, to tell the pace by.
    private val recent = ArrayDeque<Pair<Long, Double>>()

    /// [map]: hrAbove, hrBelow (bpm), everyMeters, everySeconds, paceFaster,
    /// paceSlower (s/km); a missing or 0 value is off.
    fun configure(context: Context, map: Map<String, Int>?) {
        hrAbove = map?.get("hrAbove") ?: 0
        hrBelow = map?.get("hrBelow") ?: 0
        everyMeters = map?.get("everyMeters") ?: 0
        everySeconds = map?.get("everySeconds") ?: 0
        paceFaster = map?.get("paceFaster") ?: 0
        paceSlower = map?.get("paceSlower") ?: 0
        appContext = context.applicationContext
        // Milestones count from where the workout is now.
        nextMeters = if (everyMeters > 0) (Math.floor(WorkoutService.meters / everyMeters) + 1) * everyMeters else 0.0
        val active = WorkoutService.activeMs() / 1000
        nextSeconds = if (everySeconds > 0) (active / everySeconds + 1) * everySeconds else 0L
        listOf(high, low, fast, slow).forEach { it.reset() }
        val any = hrAbove > 0 || hrBelow > 0 || everyMeters > 0 || everySeconds > 0 || paceFaster > 0 || paceSlower > 0
        if (any && !ticking) {
            ticking = true
            handler.postDelayed(tick, 1000)
        }
    }

    fun stop() {
        handler.removeCallbacks(tick)
        ticking = false
        hrAbove = 0
        hrBelow = 0
        everyMeters = 0
        everySeconds = 0
        paceFaster = 0
        paceSlower = 0
        recent.clear()
    }

    private val tick = object : Runnable {
        override fun run() {
            try {
                step()
            } catch (_: Exception) {}
            if (WorkoutService.running) handler.postDelayed(this, 1000) else ticking = false
        }
    }

    private fun step() {
        val context = appContext ?: return
        if (!WorkoutService.running || WorkoutService.paused) {
            listOf(high, low, fast, slow).forEach { it.reset() }
            recent.clear()
            return
        }
        val now = SystemClock.elapsedRealtime()
        val meters = WorkoutService.meters
        val active = WorkoutService.activeMs() / 1000

        if (everyMeters > 0 && meters >= nextMeters) {
            RunCoach.vibrate(context, DISTANCE)
            while (nextMeters <= meters) nextMeters += everyMeters
        }
        if (everySeconds > 0 && active >= nextSeconds) {
            RunCoach.vibrate(context, TIME)
            while (nextSeconds <= active) nextSeconds += everySeconds
        }

        val bpm = RunCoach.heartRate()
        if (bpm > 0) {
            if (hrAbove > 0 && high.check(bpm > hrAbove, now, context, edge = bpm > hrAbove - EDGE)) RunCoach.vibrate(context, RunCoach.EASE_OFF)
            // The heart takes a few minutes to come up.
            if (hrBelow > 0 && low.check(bpm < hrBelow && active >= 180, now, context, edge = bpm < hrBelow + EDGE)) RunCoach.vibrate(context, RunCoach.PICK_UP)
        }

        recent.addLast(now to meters)
        while (recent.size > 2 && now - recent.first().first > 60_000L) recent.removeFirst()
        val (since, from) = recent.first()
        val span = (now - since) / 1000.0
        val moved = meters - from
        // The pace of the last minute, once there is a minute and some metres.
        val pace = if (span >= 45 && moved >= 50) span / (moved / 1000) else 0.0
        if (paceFaster > 0) {
            if (fast.check(pace > 0 && pace < paceFaster, now, context)) RunCoach.vibrate(context, RunCoach.EASE_OFF)
        }
        if (paceSlower > 0) {
            if (slow.check(pace > paceSlower || (pace == 0.0 && span >= 45), now, context)) {
                RunCoach.vibrate(context, RunCoach.PICK_UP)
            }
        }
    }

    /** Beats inside a heart rate bound that still count as on its edge after an alert. */
    private const val EDGE = 4
}

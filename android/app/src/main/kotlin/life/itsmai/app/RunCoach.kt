// its mAI life: guides a run while it is recorded: vibrates the phone and
// the Helio Strap when the heart rate leaves the phase's target (ease off,
// pick up) and at every change of phase. Works with the screen off.
// SPDX-License-Identifier: GPL-3.0-only
package life.itsmai.app

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager

object RunCoach {
    /// Phase kinds, as the app numbers them.
    private const val WORK = 2
    private const val RECOVER = 3

    /// Vibration codes (on, off, on, … ms).
    val EASE_OFF = longArrayOf(700, 300, 700)
    val PICK_UP = longArrayOf(150, 120, 150, 120, 150)
    val BACK_IN = longArrayOf(120)
    val WORK_START = longArrayOf(150, 100, 150, 100, 700)
    val RECOVER_START = longArrayOf(900)
    val DONE = longArrayOf(600, 250, 600, 250, 600)
    val COUNTDOWN = longArrayOf(80)

    private data class Phase(val kind: Int, val seconds: Int, val low: Int, val high: Int, val guard: Int)

    private var plan: List<Phase> = emptyList()
    private var appContext: Context? = null
    private val handler = Handler(Looper.getMainLooper())
    private var phaseIndex = -1
    private var out = 0 // -1 low, 1 high
    private var outSince = 0L
    private var lastAlert = 0L
    private var alerted = false
    private var finished = false

    /// [flat]: per phase kind, seconds, low bpm, high bpm, guard (1 low, 2 high).
    fun configure(flat: List<Int>?) {
        plan = if (flat == null) emptyList() else flat.chunked(5).filter { it.size == 5 }.map {
            Phase(it[0], it[1], it[2], it[3], it[4])
        }
    }

    fun start(context: Context) {
        stop()
        if (plan.isEmpty()) return
        appContext = context.applicationContext
        phaseIndex = -1
        finished = false
        handler.postDelayed(tick, 1000)
    }

    fun stop() {
        handler.removeCallbacks(tick)
        out = 0
        alerted = false
    }

    private val tick = object : Runnable {
        override fun run() {
            try {
                step()
            } catch (_: Exception) {}
            if (WorkoutService.running && plan.isNotEmpty()) handler.postDelayed(this, 1000)
        }
    }

    private fun step() {
        if (!WorkoutService.running || WorkoutService.paused) {
            out = 0
            return
        }
        val seconds = (WorkoutService.activeMs() / 1000).toInt()
        var t = 0
        var index = plan.size
        var into = 0
        var left = -1
        for ((i, p) in plan.withIndex()) {
            if (p.seconds == 0 || seconds < t + p.seconds) {
                index = i
                into = seconds - t
                left = if (p.seconds == 0) -1 else t + p.seconds - seconds
                break
            }
            t += p.seconds
        }
        if (index >= plan.size) {
            if (!finished) {
                finished = true
                vibrate(DONE)
            }
            return
        }
        if (index != phaseIndex) {
            val first = phaseIndex < 0
            phaseIndex = index
            out = 0
            alerted = false
            if (!first) {
                vibrate(
                    when (plan[index].kind) {
                        WORK -> WORK_START
                        RECOVER -> RECOVER_START
                        else -> RECOVER_START
                    },
                )
            }
            return
        }
        val phase = plan[index]
        // The last three seconds before a hard repeat count down.
        val next = plan.getOrNull(index + 1)
        if (next != null && next.kind == WORK && left in 1..3) vibrate(COUNTDOWN)
        guard(phase, into)
    }

    private fun guard(phase: Phase, into: Int) {
        val bpm = heartRate()
        if (bpm <= 0) return
        val now = SystemClock.elapsedRealtime()
        // The heart lags: no "pick up" before it had time to rise.
        val lowGrace = if (phase.kind == WORK) 60 else 180
        // Hysteresis: once out, it counts as back only a few beats inside the bound, toward the zone's centre, so
        // a rate sitting on the edge doesn't buzz "back in" and "out" by turns.
        val margin = hysteresis(phase.low, phase.high)
        if (out == 1 && phase.guard and 2 != 0 && bpm <= phase.high && bpm > phase.high - margin) return
        if (out == -1 && phase.guard and 1 != 0 && bpm >= phase.low && bpm < phase.low + margin) return
        val state = when {
            phase.guard and 2 != 0 && bpm > phase.high -> 1
            phase.guard and 1 != 0 && bpm < phase.low && into >= lowGrace -> -1
            else -> 0
        }
        if (state == 0) {
            if (alerted) vibrate(BACK_IN)
            out = 0
            alerted = false
            return
        }
        if (state != out) {
            out = state
            outSince = now
            alerted = false
            return
        }
        // Out for a while (10 s above, 20 s below), then again every 30 s.
        val wait = if (state > 0) 10_000L else 20_000L
        if (now - outSince < wait) return
        if (alerted && now - lastAlert < 30_000L) return
        vibrate(if (state > 0) EASE_OFF else PICK_UP)
        alerted = true
        lastAlert = now
    }

    /** Beats inside a bound that count as back in: a quarter of the zone, 2 to 6. */
    fun hysteresis(low: Int, high: Int): Int = ((high - low) / 4).coerceIn(2, 6)

    fun heartRate(): Int {
        if (HrSensor.connected && SystemClock.elapsedRealtime() - HrSensor.lastBeatAt < 5000 && HrSensor.hr > 0) return HrSensor.hr
        val strap = life.itsmai.app.helio.HelioStrap
        if (System.currentTimeMillis() - strap.heartRateAt < 10_000 && strap.heartRate > 0) return strap.heartRate
        return 0
    }

    private fun vibrate(pattern: LongArray) {
        vibrate(appContext ?: return, pattern)
    }

    fun vibrate(context: Context, pattern: LongArray) {
        try {
            val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
            }
            val timings = longArrayOf(0) + pattern
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vibrator?.vibrate(VibrationEffect.createWaveform(timings, -1))
            } else {
                @Suppress("DEPRECATION")
                vibrator?.vibrate(timings, -1)
            }
        } catch (_: Exception) {}
        // The strap on the wrist or chest feels it even with the phone in a bag.
        life.itsmai.app.helio.HelioStrap.buzzSoon(context, pattern.map { it.toInt() })
    }
}

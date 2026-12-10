// its mAI life: the Helio Strap's records as plain lists and maps for Flutter.
// SPDX-License-Identifier: GPL-3.0-only
package life.itsmai.app.helio

import org.openstrap.protocol.history.ActivitySample
import org.openstrap.protocol.history.DailyMaxHeartRate
import org.openstrap.protocol.history.HrvRmssd
import org.openstrap.protocol.history.HrvSdnn
import org.openstrap.protocol.history.OsaResult
import org.openstrap.protocol.history.PaiRecord
import org.openstrap.protocol.history.RestHrRealtime
import org.openstrap.protocol.history.RestingHeartRate
import org.openstrap.protocol.history.SecondHeartRate
import org.openstrap.protocol.history.SkinTemperatureSample
import org.openstrap.protocol.history.SleepBreathRate
import org.openstrap.protocol.history.SleepResult
import org.openstrap.protocol.history.SleepSpO2Sample
import org.openstrap.protocol.history.SleepStage
import org.openstrap.protocol.history.SleepStageType
import org.openstrap.protocol.history.SpO2Reading
import org.openstrap.protocol.history.SportEffect
import org.openstrap.protocol.history.SpotHeartRate
import org.openstrap.protocol.history.StressSample
import org.openstrap.protocol.history.TodayActivityExtended
import java.time.ZoneId

internal object HelioExport {
    /** Health Connect's stage codes, which the Flutter side keeps. */
    private fun stageType(t: SleepStageType) = when (t) {
        SleepStageType.AWAKE -> 1
        SleepStageType.LIGHT -> 4
        SleepStageType.DEEP -> 5
        SleepStageType.REM -> 6
        SleepStageType.UNKNOWN -> 2
    }

    @Suppress("CyclomaticComplexMethod", "LongMethod")
    fun toMap(h: HistoryHaul, zone: ZoneId = ZoneId.systemDefault()): Map<String, Any?> {
        // Minutes: steps, heart rate (-1 none), mode, intensity.
        val minutes = mutableListOf<List<Long>>()
        // Per-second heart rate summed up per minute: [epoch minute, mean, low, high].
        val seconds = sortedMapOf<Long, MutableList<Int>>()
        val spot = mutableListOf<List<Long>>()
        val spo2 = mutableListOf<List<Number>>()
        val stress = mutableListOf<List<Long>>()
        val temp = mutableListOf<List<Number>>()
        val hrv = mutableListOf<List<Number>>()
        val resting = mutableListOf<List<Long>>()
        val maxHr = mutableListOf<List<Long>>()
        val breath = mutableListOf<List<Long>>()
        val pai = mutableListOf<List<Number>>()
        val effects = mutableListOf<Map<String, Any?>>()
        val extended = mutableListOf<List<Long>>()
        val sleeps = mutableListOf<Map<String, Any?>>()
        // Breathing disturbances in a night: [belong time, desaturations, valid seconds, score].
        val osa = mutableListOf<List<Long>>()
        for (r in h.records) when (r) {
            is ActivitySample -> if (r.isWorn || r.steps > 0) {
                minutes += listOf(r.timestamp, r.steps.toLong(), (r.heartRate ?: -1).toLong(), r.mode.toLong(), r.intensity.toLong())
            }
            is SecondHeartRate -> r.heartRate?.let { seconds.getOrPut(r.timestamp / 60) { mutableListOf() } += it }
            is SpotHeartRate -> r.heartRate?.let { spot += listOf(r.timestamp, it.toLong()) }
            is SpO2Reading -> if (r.isPlausible) spo2 += listOf(r.timestamp, r.spo2, if (r.isAuto) 1 else 0)
            is SleepSpO2Sample -> if (r.spo2 in 80..100) spo2 += listOf(r.timestamp, r.spo2, 2)
            is StressSample -> if (!r.isLikelyGap && r.stress <= 100) stress += listOf(r.timestamp, r.stress.toLong(), if (r.allDay) 1L else 0L)
            is SkinTemperatureSample -> r.skinCelsius?.let { temp += listOf(r.timestamp, it.toDouble()) }
            is HrvRmssd -> if (r.rmssd in 1..300) hrv += listOf(r.timestamp, r.rmssd.toDouble())
            is HrvSdnn -> if (r.sdnnMs in 1.0..300.0) hrv += listOf(r.timestamp, -r.sdnnMs)
            is RestingHeartRate -> if (r.heartRate in 30..120) resting += listOf(r.timestamp, r.heartRate.toLong())
            is RestHrRealtime -> Unit
            is DailyMaxHeartRate -> if (r.maxHeartRate in 60..230) maxHr += listOf(r.timestamp, r.maxHeartRate.toLong())
            is SleepBreathRate -> if (r.breathRate in 4..40) breath += listOf(r.timestamp, r.breathRate.toLong())
            is PaiRecord -> pai += listOf(r.timestamp, r.dailyPai.toDouble(), r.totalPai.toDouble(), r.restHr, r.maxHr)
            is SportEffect -> effects += mapOf(
                "t" to r.timestamp, "vo2max" to r.vo2max?.toDouble(), "recovery" to r.recoveryTimeMinutes,
                "aerobic" to r.aerobicTrainingEffect?.toDouble(), "anaerobic" to r.anaerobicTrainingEffect?.toDouble(),
                "epoc" to r.epoc?.toDouble(), "loadWeek" to r.trainingLoadWeekly?.toDouble(),
                "maxHr" to r.maximalHeartRate,
            )
            is TodayActivityExtended -> extended += listOf(r.timestamp, r.steps.toLong(), r.calories.toLong(), r.distanceCm.toLong(), r.floorCount.toLong())
            is SleepResult -> sleepOf(r, zone)?.let { sleeps += it }
            is OsaResult -> if (r.odiValidTime > 0) osa += listOf(r.timestamp, r.odNumRefined.toLong(), r.odiValidTime, r.odiScore.toLong())
            else -> Unit
        }
        val workouts = h.workouts.map { w ->
            val s = w.summary
            mapOf(
                "start" to s.trackId, "sport" to s.sportType, "subtype" to s.subtype, "total" to s.totalTime,
                "exercise" to s.exerciseTime, "kcal" to s.calories, "avgHr" to s.averageHeartRate, "maxHr" to s.maxHeartRate,
                "minHr" to s.minHeartRate, "aerobic" to s.aerobicTrainingEffect?.toDouble(),
                "anaerobic" to s.anaerobicTrainingEffect?.toDouble(), "load" to s.trainingLoad, "vo2max" to s.vo2max,
                "steps" to s.steps,
                // 1 Hz heart rate as [ms, bpm].
                "hr" to w.detail?.heartRate?.map { (t, bpm) -> listOf(t, bpm.toLong()) },
            )
        }
        val readiness = h.readiness.map {
            mapOf(
                "day" to it.day, "score" to it.score, "hrv" to it.hrvScore, "resting" to it.restingHrScore,
                "temp" to it.skinTemperatureScore, "breath" to it.breathingScore, "physical" to it.physicalScore,
                "mental" to it.mentalScore, "sleepHrv" to it.sleepHrv, "sleepResting" to it.sleepRestingHr,
            )
        }
        return mapOf(
            "minutes" to minutes,
            "hrMinutes" to seconds.map { (m, v) -> listOf(m, v.average().toLong(), v.min().toLong(), v.max().toLong()) },
            "spot" to spot, "spo2" to spo2, "stress" to stress, "temp" to temp, "hrv" to hrv, "resting" to resting,
            "maxHr" to maxHr, "breath" to breath, "pai" to pai, "effects" to effects, "extended" to extended, "osa" to osa,
            "sleep" to sleeps, "workouts" to workouts, "readiness" to readiness,
            "failed" to h.failedTypes, "fastRecharge" to h.fastRecharge,
        )
    }

    private fun stagesOf(r: SleepResult, stages: List<SleepStage>, zone: ZoneId) = stages
        .filter { it.stop > it.start }
        .map { listOf(r.resolveTime(it.start, zone) * 1000, r.resolveTime(it.stop, zone) * 1000, stageType(it.type).toLong()) }

    private fun sleepOf(r: SleepResult, zone: ZoneId): Map<String, Any?>? {
        val naps = r.shortSleeps.filter { it.stop > it.start }.map { listOf(r.resolveTime(it.start, zone) * 1000, r.resolveTime(it.stop, zone) * 1000) }
        if (!r.hasMainSleep && naps.isEmpty()) return null
        return mapOf(
            "main" to r.hasMainSleep,
            "start" to r.resolveTime(r.mainSleepStart, zone) * 1000,
            "end" to r.resolveTime(r.mainSleepEndFixed, zone) * 1000,
            "score" to r.sleepScore.takeIf { it in 1..100 },
            "avgHr" to r.averageHeartRate.takeIf { it in 30..200 },
            "stages" to stagesOf(r, r.mainStages, zone),
            "naps" to naps,
            "napStages" to stagesOf(r, r.shortStages, zone),
        )
    }
}

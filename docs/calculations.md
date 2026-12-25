# How its mAI life calculates

What the app works out from the Helio Strap, Health Connect and what you log, and where each number comes from. Several methods are taken from [unstrap](https://github.com/sayed0am/unstrap) (MIT), whose [calculations](https://github.com/sayed0am/unstrap/blob/main/docs/algorithms/calculations.md) and [recovery](https://github.com/sayed0am/unstrap/blob/main/docs/algorithms/recovery.md) documents describe them in full. Those are marked **(unstrap)**.

None of this is a diagnosis. The scores are estimates from consumer sensors.

## Contents

1. [Where the numbers come from](#1-where-the-numbers-come-from)
2. [Your heart profile](#2-your-heart-profile)
3. [Recovery, readiness and energy](#3-recovery-readiness-and-energy)
4. [Sleep](#4-sleep)
5. [Training load, strain, fitness and form](#5-training-load-strain-fitness-and-form)
6. [VO2max and fitness age](#6-vo2max-and-fitness-age)
7. [Early warning for getting ill](#7-early-warning-for-getting-ill)
8. [During a workout](#8-during-a-workout)
9. [Getting the data off the strap](#9-getting-the-data-off-the-strap)

---

## 1. Where the numbers come from

**Device or app.** The wearables page labels what the strap reports (`Band` / `strap`) and what the app works out (`App` / `app`):

| From the strap | Worked out in the app |
|---|---|
| Heart rate (per second and per minute), steps, distance, floors, active kcal | Resting, mean and highest heart rate of a day |
| Sleep stages, naps, the strap's sleep score | Sleep quality score, sleep debt, regularity, sleep health |
| HRV (RMSSD) and blood oxygen through the night, breathing rate, skin temperature | The night's HRV, SpO2 and breathing (means over the night) |
| Stress per minute | The day's stress (mean and highest) |
| Readiness (morning), PAI | Recovery (morning), energy (minute by minute) |
| VO2max from its workouts | VO2max estimate, fitness age |
| Oxygen drops in the night (ODI) | – |

**One place for a day's figures** (`DayFigures`). HRV, stress, blood oxygen and breathing are always worked out from the strap's readings as kept by the minute, whichever sync brought them. The day summaries (Health Connect, older syncs) stand in where the strap has none. Every sync writes the figures back into the summaries for the days it touched, so recovery, the illness check and the morning check-in use the same numbers as the cards.

**Night figures belong to the day you woke up.** A night's window is the sleep kept for that morning, with 30 minutes either side; without a recorded night it is 18:00 the evening before to noon. HRV at 01:00 on the 19th and at 23:30 on the 18th both count for the 19th.

## 2. Your heart profile

* **Maximum heart rate:** set by hand, else found in your workouts: the highest rate held for five readings in a row (one spike doesn't count) over the last year. Two peaks within 5 bpm confirm each other; otherwise the second highest counts. With fewer than three workouts it is at least 220 − age.
* **Resting heart rate:** set by hand, else the median of the days of the last 30 (or 90) that have one.
* **Zones:** from the heart rate reserve (Karvonen, the default): zone floor = resting + share × (max − resting). Without reserve, a share of the maximum.

## 3. Recovery, readiness and energy

**Recovery** (`App · morgens`, 0–100). Once 7 earlier valid nights exist (asleep 3 h or more, with HRV and resting heart rate), it is unstrap's readiness:

* Each contributor against your own baseline: median and MAD of up to 60 earlier valid nights. Changes under half a scale unit count as noise.
* A logistic curve turns the deviation into points.
* Contributors: HRV (the week's ln HRV weighted with last night's), resting heart rate, sleep, sleep balance (debt, below).
* One collapsed signal (HRV or resting heart rate very low) caps the score, so a good night can't average it away.

Before that, a simpler score: last night's sleep, HRV and resting heart rate against the 30 days before. Alcohol the evening before and a hard training day lower it.

**Readiness** (`Band · morgens`) is the strap's own morning score, shown as it comes.

**Energy** (`App · jetzt`, 0–100, **unstrap**) is a body battery simulated minute by minute over the week before:

* Sleep recharges by stage.
* Effort drains by heart rate reserve.
* Being awake drains slowly.
* The card shows the value at waking and now, with what recharged and drained it.

## 4. Sleep

**Sleep quality score** (the app's own, 0–100): long enough (40), little time awake in bed (25), enough deep and REM sleep (20), close to the planned bedtime (15). Without stages, their share goes to duration and efficiency.

**Sleep debt (unstrap).** Over the last 14 nights, oldest first. Naps count and missing nights are skipped. For each night, shortfall d = need − asleep:

* short night (d ≥ 0): debt = debt × 0.906 + d
* long night (d < 0): debt = max(0, debt × 0.906 − min(surplus, 2 h))

0.906 halves old debt over a week. It needs 7 of the 14 nights. Up to an hour counts as none.

The app adds a plan on top:

* Tonight: need + extra. The extra is a quarter of the debt, 30 to 90 minutes, in quarter hours.
* A bedtime: wake goal − tonight − 15 min to fall asleep.
* How many nights of that extra clear it, counted with the same decay.

**Sleep Regularity Index (unstrap, Phillips 2017).**

* Each of 8 noon-to-noon days is split into 1,440 minutes: asleep (sleep stages, or the whole night without stages), awake, or unknown (no night).
* Each minute is compared with the same minute the next day.
* SRI = −100 + 200 × matches ÷ valid pairs. 100 is an identical schedule every day.
* Needs 120 hours of valid pairs.
* Bands (UK Biobank fifths): under 72 irregular, 72–78 fair, 79–86 regular, 87+ very regular.

**Sleep health (unstrap, 0–3):** one point each for 7–9 h asleep (7–8.5 h from 65), at most 30 min awake or 90 % of the night asleep, and SRI ≥ 72.

**Chronotype** (Munich ChronoType Questionnaire, Roenneberg 2003/2012, from the nights kept instead of asked):

* Over the last four weeks, the middle of sleep on work days (MSW) and on free days (MSF). Free days are weekends and days marked off in the day planner. It needs 3 work and 2 free nights.
* Sleep caught up on free days pushes MSF later, so it is corrected: if free-day sleep (SDf) is longer than work-day sleep (SDw), MSFsc = MSF − (SDf − SDweek) ÷ 2, with SDweek = (5 × SDw + 2 × SDf) ÷ 7.
* Types by MSFsc: before 2:30 very early, to 3:30 early, to 4:30 intermediate, to 5:30 late, after that very late.
* Social jetlag = |MSF − MSW|. Over an hour is shown as worth narrowing.

**Sleep rhythm tracker:**

* The goal is a chronotype (its wake time puts the middle of your sleep need at the type's centre, e.g. early with 8 h: up at 7:00) or a wake time of your own.
* The plan starts at your median wake time of the last week, rounded to a quarter hour.
* It moves a step (10, 15 or 30 min) toward the goal once you kept the current step (woke within 20 min) for the set number of mornings (3 by default).
* Bedtime = wake time − sleep need − 15 min to fall asleep.
* With "sleep goals follow" on, the profile's wake and bed goals move with each step, so the sleep page and the day planner use them.

**Breathing disturbances:** the strap's oxygen drops per hour asleep (ODI), per night, over the range picked. Under 5 is usual.

## 5. Training load, strain, fitness and form

* **Workout load:** minutes weighted by heart rate zone 1–5 (Edwards' TRIMP), zones from the heart rate reserve. Minutes under 50 % (pauses between boulders or sets) count nothing. Without a course the mean heart rate stands in; without any heart rate, an estimate from the sport and how hard it felt.
* **7-day and 28-day load, ratio:** acute = last 7 days; chronic = weekly mean of the last 28. The ratio needs two weeks: under 0.8 low, to 1.3 good, to 1.5 high, above very high.
* **Strain (unstrap, 0–21):** 21 × (1 − e^(−load ÷ 180)), a fixed curve. 50 → 5.1, 100 → 9.0, 180 → 13.3, 360 → 18.2.
* **Fitness, fatigue and form (unstrap):** fitness moves toward each day's load by 1 − e^(−1/42) a day, fatigue by 1 − e^(−1/7). Both start at the first week's mean, over up to 90 days. Form = fitness − fatigue before the latest day. Below zero you carry fatigue; above zero you are fresh.

## 6. VO2max and fitness age

* **Estimate** (`App`): the heart rate ratio method (Uth et al. 2004), VO2max ≈ 15.3 × HRmax ÷ HRrest. It uses your own maximum (section 2) and resting rate (set by hand, else the median of 14 days).
* The VO2max page plots it week by week over a year, each week with its own resting rate.
* The strap's value (`Band`, from its workouts) is shown beside it, not mixed in.
* **Fitness level:** Cooper Institute norms by age group and sex, rounded.
* **Fitness age:** the age at which your value is the average ("good" middle) for your sex, between the age groups' midpoints, 20 to 80.
* **Raising it:** once a week VO2max intervals (4–6 × 3–5 min in zone 5, as long easy in between), on top of 2–3 easy zone 2 runs. The run mode "VO2max intervals" guides it.

## 7. Early warning for getting ill

Last night's resting heart rate, HRV, skin temperature, breathing rate and blood oxygen are each set against your own last four weeks (median and spread). The more of them are well off, the more likely an infection is coming (studies show such changes one to three days before symptoms). Alcohol the evening before and a hard workout push the heart the same way, so they count against a warning that rests on the heart alone.

## 8. During a workout

* **Zone coach and alerts:** out of the zone for 10 s above or 20 s below (after a grace period while the heart rises), then again every 30 s.
* **Hysteresis:** once alerted, "back in" counts only a few beats inside the bound, toward the zone's centre: a quarter of the zone, 2 to 6 beats. For your own heart rate alerts it is 4 beats. A rate sitting on the edge doesn't buzz out and in by turns.
* **A workout on the strap:** while the phone records without another strap, the Helio Strap runs a workout session of its own. Its stop is kept until the strap confirms it, and sent again on the next connection when needed: an open workout stops the strap from measuring stress, HRV and blood oxygen.

## 9. Getting the data off the strap

* **Sync cursors:** per data type, where the next read starts. For HRV, blood oxygen, breathing and sleep, an empty answer before today asks again from the next midnight, because the strap answers nothing from a time after a day's last record although later nights are stored.
* **Background pulls:** while connected, the stay-connected service pulls every 1, 5, 10, 15 (default) or 60 minutes. With the app closed the pull goes to a queue in the app's no-backup files, and the cursors move at once. The app stores the queue on its next sync.
* **Watchdog:** while the strap is worn it flags these as overdue:
  * stress, after 4 hours without one in the day (8:00 to 22:00);
  * HRV, blood oxygen and breathing, when the newest is over 26 hours old from 10:00.

  It first reads the last nights and stress again. If they are still missing an hour later, a notification (at most every 12 hours) says what to check: a workout left running on the strap, the measurement switches, the fit, a restart.

## 10. Experimental: restless while sitting

Off until turned on (Settings, Experimental). Latent rest stress: sitting still while the body runs as if under load.

* **Still:** no steps for 10 minutes or more in a row, awake (outside the night), heart rate measured.
* **Baseline:** the median heart rate and HRV of such still minutes over the last 14 days. It needs 2 hours of still minutes, and is worked out anew once a day.
* **Event:** within a still stretch of at least 10 minutes, the heart rate is at baseline + 8, 9 (default) or 10 bpm, or the HRV is 20 % or more under its baseline, for 5 minutes without a break.
* **Cooldown:** 20 minutes after each event.
* **Live:** the strap service runs the same rule after every background pull. An event from the last 15 minutes gets a soft double tap on the strap and a silent notification with one small thing to do. The page shows the baseline and the last 14 days' events, by day and by hour.


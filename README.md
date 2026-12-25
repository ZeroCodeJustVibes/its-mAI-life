# its mAI life

A private habit and life tracker for Android: habits, tasks, calendar and
health data in one place, with a reward system that counts real work and not
just ticked boxes.

> **Based on Streak by InlitX.** its mAI life is a fork of
> [Streak](https://github.com/InlitX/streak), a free and open source habit
> tracker, and builds on its code under the GNU GPL v3.

## Status

Work in progress. The plan, the feature comparison and the design mockups are
in [`docs/COMPARISON.md`](docs/COMPARISON.md). How every score and figure is
worked out is in [`docs/calculations.md`](docs/calculations.md).

Android is the main target. The desktop code (Linux, Windows, macOS) is kept so
it still compiles, but desktop builds are not shipped for now.

## Features

- **Habits** from Streak, with four goal cards (Do it, Avoid it, Reach an
  amount, Stay under), a minimum for bad days, a long-press amount, habit
  stacking ("do after") and editable past days.
- **Today** shows pinned start-of-day and end-of-day cards (they stay until
  you tick them off), today's calendar events and due tasks, special cards for
  workouts and sleep, and recommended habits for a fresh start.
- **Tasks and calendar** through [DAVx5](https://www.davx5.com/): pick task
  lists (OpenTasks or Tasks.org) and calendars by title. Urgent and overdue
  tasks are highlighted, finished tasks earn points, and a "task habit"
  counts the tasks done per day. jtx Board is not supported.
- **Health Connect**: steps, sleep, heart rate and exercise sessions. Watches
  and bands work through their app, and Gadgetbridge works if your version
  writes to Health Connect.
- **Workouts**: record with the phone (GPS distance and elevation, steps,
  run as a foreground service so it survives the screen turning off) or
  enter one afterwards. Metrics follow the sport, so a bike ride has no steps.
- **Amazfit Helio Strap**: paired directly, without the Zepp app, using the
  strap's key (read once from your Zepp account, or entered by hand). The app
  syncs heart rate, steps, sleep with stages, HRV, resting heart rate, blood
  oxygen, breathing, skin temperature, stress, PAI, readiness, VO2max and the
  strap's workouts. It also shows live heart rate (which phone workouts record),
  finds and restarts the strap, and sets its measuring, alerts, alarms and your
  profile. The key stays on the device and is never put in a backup.
- **Motivation**: points, levels, achievements, a discipline score, a story
  journey and rewards you set yourself. It can be turned off.
- **Sync**: a shared folder (as in Streak) or WebDAV, both opt-in. The WebDAV
  password stays on the device and is never put in a backup.
- **Four app styles**: Classic, Minimal, Express and Neon.

### Permissions

INTERNET is only used for WebDAV sync, map tiles, and the one-time Zepp
sign-in that reads the Helio Strap's key. Calendar, task, location, activity
recognition and Health Connect permissions are asked for when you turn the
matching feature on, and never before.

## Privacy: what goes online

Your health data stays on the phone. The app has no server, no analytics and no tracking. The Helio Strap talks to the app over Bluetooth only, and nothing the strap records is sent to Zepp or anyone else. The app connects to the internet only in these cases:

- **Zepp sign-in** (only if you choose it to get the strap's key): Zepp's own login page in a WebView, then one request for your device list. The cookies are deleted right after. You can enter the key by hand instead and skip Zepp completely.
- **Firmware check** (only when you tap it): your Zepp token, the strap's model, serial and firmware version go to Zepp to ask for an update. A download is MD5-checked.
- **Weather** (off until you turn it on): your rounded location goes to Open-Meteo.
- **Workout maps**: opening a workout with GPS loads map tiles for that area from OpenStreetMap.
- **WebDAV sync** (off until you set it up): your backup goes to the server you entered.
- **InfluxDB sync** (off until you set it up): your habits, tracker entries, health data and the strap's readings by the minute go, continuously, to the InfluxDB you entered (https only; the token stays on the phone). With the app closed, the strap's background service writes its readings there too.
- **AI ideas for the day plan** (off until you enter an OpenRouter key): short, anonymous prompts go to OpenRouter.
- Links you tap (GitHub, Ko-fi, guides) open in your browser.

## Install and updates

Install with [Obtainium](https://github.com/ImranR98/Obtainium) from
`https://github.com/ZeroCodeJustVibes/its-mAI-life`:

- **Stable**: full releases (`v0.2.0` and so on), made by hand.
- **Dev**: every push builds a signed pre-release `v<version>-dev.<build>`.
  Turn on "Include prereleases" in Obtainium to follow them. Only the newest
  few dev builds are kept.

Most phones need the `arm64-v8a` APK.

## Building

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi
```

The pinned Flutter version is in `.github/workflows/android.yml`.

## License and credits

its mAI life is free software, licensed under the **GNU General Public License,
version 3 only** ([LICENSE](LICENSE)), with the additional term from
[ADDITIONAL_TERMS.md](ADDITIONAL_TERMS.md) under section 7(b) of the license.

### Streak by InlitX (code)

This project is based on **Streak** by **InlitX**
(<https://github.com/InlitX/streak>), Copyright (C) 2026 InlitX,
GPL-3.0-only. It was imported from upstream commit
`ad97ef838358bfe222e2fb0c45624598abb8069d`; the import commit is kept
unmodified in the git history. As Streak's additional terms require, the app
shows **"Based on Streak by InlitX"** on its About screen, and the source keeps
Streak's copyright notices and `ADDITIONAL_TERMS.md`.

If you like the app, please support the original
[Streak project](https://github.com/InlitX/streak) too.

### Frequent Habits by FrequeNCy144 (ideas only)

Several features were inspired by
[Frequent Habits](https://github.com/FrequeNCy144/Frequent-Habits) by
FrequeNCy144: streak badges and real-life rewards, earned rest days, minimum
viable goals, habit stacking, a discipline score, monthly reviews and WebDAV
sync. **No code from Frequent Habits is used.** These features were written
from scratch for this project. Thank you for the ideas!

### unstrap by sayed0am (code, MIT)

The Helio Strap support uses the protocol module of
[unstrap](https://github.com/sayed0am/unstrap) by sayed0am, MIT license
(`android/app/src/main/kotlin/org/openstrap/`, with its license next to it).
The connector, history sync and Zepp sign-in in
`android/app/src/main/kotlin/life/itsmai/app/helio/` are adapted from unstrap's
app, and so are the notification and call buzzes, health alerts, off-wrist
reminder, firmware updates and the strap's workout session. The readiness
baseline (`lib/features/trackers/data/readiness.dart`) and Energy
(`lib/features/trackers/data/energy.dart`), sleep debt
(`lib/features/trackers/data/sleep_debt.dart`) and strain, fitness and form,
sleep regularity and sleep health (`lib/features/trackers/data/body_models.dart`)
follow unstrap's published algorithms (`docs/algorithms/recovery.md`,
`docs/algorithms/calculations.md`). Thank you for the protocol work!

### Third-party assets

Assets inherited from Streak keep their own licenses: the streak flame from
[Fluent Emoji](https://github.com/microsoft/fluentui-emoji) (MIT, Microsoft),
Fluent UI System Icons (MIT), the bundled fonts, and the focus sounds and
scenes listed in `desktop/scenes/SOURCES.txt`.

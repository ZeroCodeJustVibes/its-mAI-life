# its mAI life: feature comparison and merge plan

This started as the plan written before we built anything: it compares **Frequent Habits** (FH) and **Streak** feature by feature and proposes what **its mAI life** takes from each. The tables now show what its mAI life actually ships (status: December 2026, version 0.1.0). §6 lists what was added after the plan. its mAI life is a fork of Streak; from FH it takes ideas only, no code.

| | Frequent Habits | Streak |
|---|---|---|
| Repo | [FrequeNCy144/Frequent-Habits](https://github.com/FrequeNCy144/Frequent-Habits) | [InlitX/streak](https://github.com/InlitX/streak) |
| Stack | Kotlin + Jetpack Compose, Room DB | Flutter / Dart, Hive DB, Provider |
| Platforms | Android only (minSdk 24) | Android, Windows, Linux (iOS in progress) |
| Size | ~270 Kotlin files | ~100k lines of Dart |
| License | GPLv3 per README badge. **The repo has no LICENSE file** (see §5) | GPL-3.0-only **+ §7(b) attribution term** |

Mockups (drawn in HTML, not screenshots): [`mockups/mockups.html`](mockups/mockups.html) → rendered to
[`today.png`](mockups/today.png) · [`habit-types.png`](mockups/habit-types.png) · [`settings.png`](mockups/settings.png) · [`motivation.png`](mockups/motivation.png)

Legend: ✅ has it · ➖ partial or weaker · ❌ doesn't have it · ❓ not checked · **⚠** conflict (needs a decision)

---

## 1. Feature table

### Tracking and habit model

| Feature | FH | Streak | **its mAI life** | Notes / change |
|---|:-:|:-:|---|---|
| Yes/No habits | ✅ | ✅ | ✅ | |
| Number habits (unit + target) | ✅ | ✅ | ✅ | |
| Quit / avoid habits | ✅ `isNegative` | ✅ `negative`, relapses, money saved | ✅ Streak model, **without money** | Relapse log kept. Cost per day, money saved and the coin rewards were removed |
| **Change the type later** (do ↔ quit, reach ↔ stay under) | ❓ | ❌ | ✅ | Yes/no vs. number stays fixed so the history keeps its meaning |
| **Weekly / monthly goals** ("at most 3 drinks a week") | ✅ | ➖ daily target + frequency | ✅ Day / Week / Month goal period for number and quit habits | Card shows the period total, e.g. "2 / 3 this week" |
| **Allowance for quit habits** ("doom-scroll at most once a month") | ❓ | ❌ | ✅ slips allowed per week or month | Streak counts in periods instead of clean days |
| Fixed vs. rolling window | ✅ | ❌ | ✅ per habit | Fixed = calendar week/month, rolling = last 7/30 days |
| **Unanswered days** | ❓ | ➖ always missed | ✅ per habit: missed, skipped, or a set value (e.g. 0) | |
| **"At most" limit** (reduce a number) | ➖ (Break + Number, unclear meaning) | ✅ `atMost` + an explanation sentence | ✅ **4 goal cards**: Do it / Quit it / Reach at least / Stay under | Main UX fix you asked for. See `habit-types.png` |
| Amount presets (water, reading, time, 1-10 scale) | ❌ | ✅ | ✅ | Water preset is now **Drinks**. Past days over a "stay under" limit turn red |
| Mood / faces scale with average and target | ❓ | ➖ scale, no average | ✅ 7-day average line, mean, goal line; target via a weekly/monthly average | |
| Tap increment / hold for a bigger one | ✅ `clickIncrement` / `longPressIncrement` | ➖ one increment | ✅ both | From FH |
| Minimum viable value ("bad day" version) | ✅ | ❌ | ✅ | From FH. Shows as a partial day |
| Checklists / sub-steps | ❌ | ✅ | ✅ | |
| Schedules: daily, N×/week or month, weekdays, every N days | ✅ | ✅ | ✅ | |
| Rolling windows, weekly/monthly/yearly totals | ✅ | ➖ | ✅ | From FH (`isAggregateSum`, `PeriodicStreakCalculator`) |
| Finishable goals / challenges (e.g. "run 100 km") | ✅ accumulate / streak / success-rate | ➖ `totalGoal` | ✅ | From FH |
| Habit stacking ("after X, do Y") | ✅ | ❌ | ✅ | From FH |
| Folders / routines | ✅ colored folders, collapsible | ➖ categories only | ✅ folders **and** category chips | |
| **Groups and sections on Today** | ➖ folders | ➖ category filter | ✅ "Every day" on top, "When it happens" below (per habit or automatic); optional heading per category | Settings in the Today filter sheet. Grid view shows the order without headings |
| **Templates / recommended habits** | ❌ | ❌ | ✅ offered when creating a habit, and under Settings → Templates | Sleep, workout, steps, water/drinks and more |
| Difficulty level | ✅ | ✅ | ✅ | |
| "Why" / motivation text | ✅ | ➖ description | ✅ | |
| **Edit past days** | ➖ choose a day in the week strip | ✅ tap any day in grid or calendar, long-press for a note | ✅ Streak way, with the same ＋/− sheet as today | You asked for this |
| Day notes / photos | ✅ daily note | ✅ note, plan or done, with photo | ✅ Streak | |
| Night-owl day start | ✅ 00-16 h | ✅ | ✅ | |
| Rest days | ✅ **earned** 🌙 once the period target is met | ✅ manual rest days, vacations, "second chances" | ✅ both: earned 🌙 + vacation mode | |
| Swap scheduled day / bonus day | ✅ | ➖ | ✅ | From FH |
| Health Connect steps | ❌ | ✅ | ✅ | Fits your "steps" example |
| Health Connect sleep, heart rate, workouts | ❌ | ❌ | ✅ "Use for habits" on the Health page links each to a habit (or creates one) | |
| **Workout mode** | ❌ | ❌ | ✅ Settings → Workouts and the Workout card: sport picker (most used first), start/stop recording or a manual entry, per-sport metrics, GPS/steps, import from Health Connect (Gadgetbridge and watches that write to it) | |
| Sleep card | ❌ | ❌ | ✅ | |
| To-do list | ❌ | ✅ projects, tags, smart dates | ✅ kept | Plus DAVx5 tasks (see below) |
| **DAVx5 tasks and calendar** | ❌ | ❌ | ✅ each picked list (e.g. Personal, Shopping) in every To-Do view, due tasks and today's events on Today, a smart "Finish tasks" card counting DAVx5 tasks and to-dos | Read through DAVx5's providers; ticking a task writes back |
| **Start / end of day cards** | ❌ | ❌ | ✅ optional, pinned on Today at wake-up and bedtime | |
| Reading tracker (books, pages) | ❌ | ✅ | ➖ via presets | |

### Visualization and stats

| Feature | FH | Streak | **its mAI life** | Notes |
|---|:-:|:-:|---|---|
| Week strip on Today | ✅ selects the day | ✅ in every card | ✅ both: top strip picks the day, each card shows its own week | |
| Year heatmap | ✅ | ✅ week / month / year | ✅ | |
| Strength / discipline score | ✅ 0-100 gauge | ✅ strength bar | ✅ gauge on the Profile page, bar in cards | |
| Streak explanation ("why did my streak break?") | ✅ `StreakExplanationHelper` | ➖ | ✅ | From FH |
| Number habit chart (per day + average) | ➖ | ✅ | ✅ | |
| Most-consistent hour / weekday | ➖ | ✅ | ✅ | |
| Smart insights (patterns) | ✅ | ✅ | ✅ | |
| Monthly / yearly review slides | ✅ story slides, share | ➖ share card | ✅ FH slides + Streak share card | |
| Time capsule (note to your future self) | ✅ | ❌ | ✅ | |

### Motivation / gamification

| Feature | FH | Streak | **its mAI life** | Notes |
|---|:-:|:-:|---|---|
| Streak badges 7 → 365 days | ✅ | ❌ | ✅ | |
| Achievements (27) | ✅ | ❌ | ✅ | |
| Real-life rewards ("buy shoes at 30 days") | ✅ | ❌ | ✅ | |
| Story mode vs free play | ✅ | ❌ | ✅ optional | |
| Pixel-art room + coins + shop | ❌ | ✅ | ❌ removed | Room, coin pop-ups and costs are gone (C4 decided) |
| Confetti on a perfect day | ➖ | ✅ | ✅ | |
| Perfect-day streak | ➖ | ✅ | ✅ | |

### Sync, data and privacy

| Feature | FH | Streak | **its mAI life** | Notes |
|---|:-:|:-:|---|---|
| **WebDAV sync** (Nextcloud, Synology), QR setup, scheduled, merge with tombstones | ✅ | ❌ | ✅ **opt-in** | **⚠** Streak never uses the internet. See §3 |
| Folder sync (Syncthing or similar) | ❌ | ✅ | ✅ | Works offline |
| Sync status / pull to refresh | ✅ | ➖ | ✅ | |
| Obsidian daily-notes export | ✅ callouts, stats | ✅ vault writer | ✅ one export (FH has more options) | |
| Auto backup | ✅ daily | ✅ daily / weekly | ✅ | |
| Import from Loop, HabitBuilder, CSV | ✅ | ✅ Loop, HabitKit, Habitica, HabitBull, CSV | ✅ all of them | |
| App lock (PIN, fingerprint) | ❌ | ✅ | ✅ | |
| Archive habits | ✅ | ✅ | ✅ | |

### Look, settings and platform

| Feature | FH | Streak | **its mAI life** | Notes |
|---|:-:|:-:|---|---|
| Visual style | Bold neon, glow, purple and green | Calm; 3 designs: Classic, Minimal, Express | **⚠** Streak base + FH accents | See `today.png` |
| AMOLED / light / custom accent | ✅ | ✅ | ✅ | |
| E-Ink theme | ✅ | ❌ | ✅ | |
| Backgrounds (gradient, dots, photo) | ❌ | ✅ | ✅ | |
| **Settings layout** | ~12 flat rows, deep sub-pages | 4 groups with subtitles + style card | ✅ Streak: **5 groups** (Appearance · Preferences · Motivation · Sync & data · Reminders) + About | See `settings.png` |
| Info cards / symbol legend | ✅ | ➖ | ✅ can be turned off | |
| Focus timer + sounds | ✅ | ✅ Pomodoro, 3 clocks, scenes | ✅ Streak | |
| Widgets | ✅ 1 interactive | ✅ 7 kinds | ✅ Streak | |
| Notification actions (Done / Snooze / +amount) | ➖ | ✅ | ✅ | |
| Languages | 5, hard-coded in Kotlin files | 7+ via Weblate ARB | ✅ ARB (Streak) + FH's German strings | |
| Desktop (Windows, Linux) | ❌ | ✅ | ✅ (Flutter) | |
| Bottom nav | Today · Stats · Profile | Today · To-dos · Focus · Stats | Today · Stats · To-do · Plan · Settings | To-do and Plan can be turned off. Profile, badges and rewards open from Settings |
| Releases / updates | F-Droid | GitHub releases | ✅ every push builds a signed dev pre-release; full releases are started by hand; install with Obtainium | Needs the signing secrets in the repo |

---

## 2. What we change compared to both

1. **One goal question, four plain answers.** *Do it / Quit it / Reach at least N / Stay under N*. Each card has an example, and a live sentence below it says when a day counts ("A day counts when you log 8 000 steps or more…").
2. **One logging sheet for every day.** The same ＋/− sheet (with tap/hold increments and quick chips) opens from the Today card, from the week strip, and from any day in the heatmap. Editing a past day works exactly like editing today.
3. **The direction is visible in the list.** Number cards show `≥ 8 000` (green) or `≤ 2 h` (amber). "Stay under" bars fill toward the limit and turn red past it.
4. **Partial days.** Reaching the minimum-viable value but not the target gives a half-filled cell. It keeps the streak but counts lower in the score (FH's idea, made visible).
5. **Journey tab.** FH's profile, badges, rewards, reviews and time capsule live together in one calm tab instead of neon cards.
6. **Network is opt-in.** The app works fully offline. The internet permission is only used once you set up WebDAV (see conflict C3).

---

## 3. Conflicts: what you need to decide

| # | Conflict | FH | Streak | Recommendation |
|---|---|---|---|---|
| **C1** | **Tech stack.** The code can't be mixed: Kotlin and Dart don't combine. "Use code from both" means one app is the base and the other's logic gets *ported*. | Kotlin / Compose, Android only | Flutter, Android + desktop | **Fork Streak (Flutter)** and port FH's engines (WebDAV sync merge, periodic streaks, rest days, achievements, reviews, challenges) to Dart. Streak already has the UI you prefer and runs on desktop. |
| **C2** | **Visual style** | Neon glow, heavy cards | Calm, 3 selectable designs | Streak Classic as the base. Add FH's streak bar, 🔥/🌙 chips and folder accent as *accents*, not full glow. FH's look could become a 4th "Neon" app style later. |
| **C3** | **Network** | WebDAV needs `INTERNET` | "Never connects to the internet" is a core rule; no permission | Ship `INTERNET`, use it only for opt-in WebDAV, and say so in onboarding. Alternative: two build flavors (offline / sync). |
| **C4** | **Two reward systems** | Badges, achievements, rewards, story mode | Room + coins + shop | Keep FH's system as the main one. Room: drop it, or keep it as an optional extra paid for with coins earned from badges. (The room art is hand-drawn by @sythpixie; check its license before reusing.) |
| **C5** | **Rest days** | Earned automatically once the period target is met | Manual rest days, vacations, second chances | Keep both: earned 🌙 + manual vacation. Show a "why" explanation for each. |
| **C6** | **Scope / extras** | Focus timer, Obsidian | To-dos, focus, desk island (Windows), reading books, health steps | Keep: focus, Obsidian, health steps. **Ask:** to-dos and desk island. Drop: reading tracker (presets cover it). |
| **C7** | **Habit creation flow** | 3-step wizard | One page | One page with collapsible "Advanced" (stacking, challenge, min viable, why). |
| **C8** | **Navigation** | Today / Stats / Profile | Today / To-dos / Focus / Stats | Today / Stats / Journey / ⚙︎, with focus started from a habit or the header. Changes if to-dos stay. |
| **C9** | **Data store** | Room (SQLite) | Hive | Hive (comes with the Streak fork). FH's `syncUuid` / `updatedAt` / tombstone fields get added to the Streak models for WebDAV merging. |

---

## 4. Proposed build order

1. Fork Streak into this repo (keep the history or a squashed import, plus the LICENSE, ADDITIONAL_TERMS and copyright headers). Rename to *its mAI life* and change the package id.
2. Habit model: 4 goal cards, minimum viable, tap/hold increment, stacking, folders.
3. Unified logging sheet + past-day editing everywhere.
4. Port FH engines: periodic streaks, earned rest days, streak explanation, discipline score.
5. Journey tab: badges, achievements, rewards, monthly and yearly reviews, time capsule.
6. WebDAV sync (port `WebDavClient`, `SyncMergeEngine`, `SyncTombstoneManager`) next to folder sync.
7. Settings regrouped into 5 groups; About & credits page.
8. Optional: Neon style, E-Ink theme, room.

---

## 5. License and credits

* **Yes, you can reuse both under GPLv3**, as long as its mAI life is itself **GPLv3** and published with its source.
* **Streak is "GPL-3.0-only"** with an extra §7(b) term. Because of that, its mAI life must be **GPL-3.0-only** too, and must:
  * show **"Based on Streak by InlitX"** wherever the app shows legal notices (the About screen),
  * keep Streak's copyright notices and a copy of `ADDITIONAL_TERMS.md` in the source.
* **Frequent Habits:** the README shows a GPLv3 badge, but **the repository contains no LICENSE file**, and it doesn't say "only" or "or later". Before copying FH code, confirm the license (F-Droid's listing for `com.frequent.habits` shows the declared license), or ask the author in an issue. GPLv3, whether "only" or "or later", is compatible with GPL-3.0-only.
* Credit both projects in the README and the About screen, keep the original file headers on ported code, and mark files as modified ("Ported from Frequent Habits, modified").
* Third-party assets keep their own licenses: Fluent Emoji flame (MIT), Streak's room art by @sythpixie, and fonts and sounds in both repos.

*(This is a practical summary, not legal advice.)*

---

## 6. Added after the plan

What its mAI life gained beyond the merge plan, newest first:

* **Today sections and groups.** Habits answered every day sit on top; habits logged when they happen (quits, "stay under" limits per week or month, tracking) get their own section below. Each habit can override the automatic choice. Category headings are optional ("Group by category").
* **Unanswered days.** Per habit: count as missed, as skipped (keeps the streak), or as a set value.
* **Goal periods.** Day, week or month for number and quit habits, with a fixed or rolling window, and an allowance of slips for quit habits. Streaks then count successful weeks/months (fixed) or days that kept the window (rolling).
* **Type changes after creation.** Do ↔ quit and reach ↔ stay under.
* **Faces scale.** 7-day average line, mean and goal line in the chart.
* **Over-limit in red.** Past and present days above a "stay under" limit show in red on cards and buttons.
* **Templates** when creating a habit, the **Workouts** hub, **Health Connect linking** on the Health page, and **DAVx5 tasks** in the To-Dos tab.
* **Removed:** coin pop-ups, the room/shop, cost per day and money saved.
* **Versioning and releases.** Version starts at 0.1.0; dev pre-releases `v0.1.0-dev.N` on every push, full releases `vX.Y.Z` by hand.

# its mAI life

A private habit and life tracker for Android: habits, tasks, calendar and
health data in one place, with a reward system that counts real work and not
just ticked boxes.

> **Based on Streak by InlitX.** its mAI life is a fork of
> [Streak](https://github.com/InlitX/streak), a free and open source habit
> tracker, and builds on its code under the GNU GPL v3.

## Status

Work in progress. The plan, the feature comparison and the design mockups are
in [`docs/COMPARISON.md`](docs/COMPARISON.md).

Android is the main target. The desktop code (Linux, Windows, macOS) is kept so
it still compiles, but desktop builds are not shipped for now.

## Building

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi
```

The pinned Flutter version is in `.github/workflows/build-apk.yml`.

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

### Third-party assets

Assets inherited from Streak keep their own licenses: the streak flame from
[Fluent Emoji](https://github.com/microsoft/fluentui-emoji) (MIT, Microsoft),
Fluent UI System Icons (MIT), the bundled fonts, and the focus sounds and
scenes listed in `desktop/scenes/SOURCES.txt`.

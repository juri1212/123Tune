# TuneDash

- Build, run and see the app: `tools/run-sim.sh`. It opens most screens without tapping (`--help`). Run it with `--done` when the work is finished.
- Tests: `swift test --package-path TuneKit`. There is no Xcode test target, so logic that needs tests goes in TuneKit.
- Gestures, if a screen has no option: `DeviceInteractionSynthesize` takes `t x y`, swipe `t x1 y1 f x2 y2 0.3`, `drag x1 y1 x2 y2`, `w seconds`, and last in a chain `sender keyboard kbd text`. After "Session not found", start a session under a new name.
- Before calling PR work finished, merge `origin/main` into the branch and resolve conflicts.

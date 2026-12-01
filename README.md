# HoodaRun

A Garmin Connect–style workout calendar and builder for Apple Watch Ultra. Plan structured runs on a month calendar, push them to the Ultra's native Workout app, mirror them into Apple Calendar, and review mile and lap splits (planned vs actual) after each run.

## Features (v0.1)

- **Calendar.** A Monday-first month grid with colored bars per run type. Upcoming runs are faded, completed runs are solid, and missed or unplanned runs are gray. Tap a day to see its runs or add one.
- **Workout builder.** Warm up, repeat blocks, and cool down. Each step has an open, distance, or time goal, plus a pace range or HR zone target, with one-tap presets for easy, MP, tempo, 5K, and mile pace.
- **Library.** 67 built-in workouts generated from your paces: 1K/800m/VO2 intervals, ladders, 400s and 200s, hills, HM tempos and cruise intervals, combo sessions, mile repeats, the 1-2-3-2-1 and Mona fartleks, MP and progression long runs, easy runs with strides, shakeouts, and race-day plans (5K through marathon). Filter chips and search help you browse, and you can add your own. New built-ins appear automatically on update, and ones you delete stay deleted.
- **Lactate threshold (Threshold tab).** Estimates LT pace and LTHR from the last 90 days of runs recorded on the watch. Four methods feed it:
  1. A **30-minute threshold test** (Friel): the 30-minute average pace and the average HR over the last 20 minutes. It's built in and can be scheduled in one tap, and it's applied automatically once done.
  2. **Best sustained efforts** (12–60 min) converted to a Daniels VDOT, then to threshold pace (88% VDOT).
  3. **Heart rate vs. pace**: a weighted fit across steady minutes, read at LTHR.
  4. **Apple Watch cardio fitness** (VO₂ max), used as an approximate VDOT.

  Without a test, the results are blended and weighted by confidence. The tab then shows every training pace (Daniels), Friel HR zones, how each method contributed, and a trend chart. You can also enter a race result, set max HR, or turn on auto-update.
- **Pace zones.** Workouts target zones (Easy, MP, HM, Threshold, 10K, 5K, Mile, ± offset) instead of fixed paces, so when a user's threshold changes, the whole library and every upcoming run on the watch retune automatically.
- **Step stripe.** A Garmin-style bar on every workout, sized by estimated time: red for warm up, blue for run, gray for recovery, green for cool down.
- **Apple Watch.** Uses WorkoutKit `CustomWorkout` and `WorkoutScheduler`. Because WorkoutKit caps how many workouts can be scheduled, the app mirrors your next N upcoming runs and resyncs on every change and app launch. "Open on Apple Watch" pushes a workout to the watch instantly.
- **Apple Calendar.** Uses EventKit. Each run is created as an event and stays updated when you move, edit, or delete it.
- **Splits.** HealthKit distance samples feed interpolated mile splits, with paused time removed. Laps come from the workout's segment events, activities, or lap markers. When the lap count matches the plan, laps are labeled ("Run 3/6") and colored green or orange against the target pace.

## Run it

```bash
brew install xcodegen
cd HoodaRun
xcodegen          # generates HoodaRun.xcodeproj
open HoodaRun.xcodeproj
```

1. In **Signing & Capabilities**, pick your team. HealthKit is already in the entitlements.
2. Run on your iPhone with the Ultra paired. The simulator can't schedule to a real watch or record runs.
3. Accept the Health, Workout, and Calendar prompts, schedule a workout for today, then check the Workout app on the watch.
4. Run `⌘U` to run the split-math unit tests.

A free Apple ID works for on-device testing, but builds expire after 7 days. The $99/yr Developer Program removes that limit and is required for TestFlight.

## Layout

```
HoodaRun/
  App/HoodaRunApp.swift          app entry + tabs
  Models/                        WorkoutSpec (Codable), PaceProfile, SwiftData models, built-ins
  Services/
    WorkoutKitService.swift      WorkoutSpec → CustomWorkout, watch scheduling
    CalendarService.swift        EventKit sync
    HealthService.swift          HealthKit reads, pause/lap detection, analysis
    SplitCalculator.swift        pure split math (unit-tested)
    PlanCoordinator.swift        keeps calendar ↔ watch ↔ Apple Calendar in sync
  Views/                         Calendar, DayDetail, Library, WorkoutEditor, History, Settings
HoodaRunTests/                   SplitCalculator tests
```

## Roadmap

- **v0.2 Strava auto-upload.** OAuth via `ASWebAuthenticationSession`, an `HKObserverQuery` with background delivery, a TCX built from the route, HR, and laps, and `POST /uploads`, named after the planned workout.
- Drag-and-drop rescheduling on the calendar.
- Training plans: multi-week blocks generated from a goal race, reusing the mcp-garmin plan rules (strength 2×/week).
- Strength days on the calendar.
- A watchOS companion and complication.
- An Ultra 4 vs Forerunner 970 comparison write-up for yashhooda.ai.

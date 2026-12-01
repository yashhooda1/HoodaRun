import Foundation
import Observation
import SwiftData

/// Single place that keeps the calendar, Apple Watch and Apple Calendar in sync.
@MainActor
@Observable
final class PlanCoordinator {
    var paces = PaceProfile.load() { didSet { paces.save() } }
    var healthAuthorized = false
    var watchAuthorized = false
    var calendarAuthorized = false
    var lastSyncMessage: String?

    // Lactate threshold
    var threshold: ThresholdResult? = ThresholdStore.load() { didSet { ThresholdStore.save(threshold) } }
    var autoUpdateFromTraining = UserDefaults.standard.bool(forKey: ThresholdStore.autoUpdateKey) {
        didSet { UserDefaults.standard.set(autoUpdateFromTraining, forKey: ThresholdStore.autoUpdateKey) }
    }
    var maxHROverride: Int? = (UserDefaults.standard.object(forKey: ThresholdStore.maxHRKey) as? Int) {
        didSet { UserDefaults.standard.set(maxHROverride, forKey: ThresholdStore.maxHRKey) }
    }
    var isEstimatingThreshold = false
    var thresholdMessage: String?
    private var testJustCompleted = false

    // MARK: Lifecycle

    func bootstrap(_ context: ModelContext) async {
        seedTemplatesIfNeeded(context)
        await requestPermissions()
        await refresh(context)
    }

    func refresh(_ context: ModelContext) async {
        await matchCompleted(context)
        await resyncWatch(context)
        if testJustCompleted || (autoUpdateFromTraining && ThresholdStore.isStale) {
            testJustCompleted = false
            await recalculateThreshold(context)
        }
    }

    func requestPermissions() async {
        do {
            try await HealthService.shared.requestAuthorization()
            healthAuthorized = true
        } catch {
            healthAuthorized = false
        }
        watchAuthorized = await WatchScheduler.shared.requestAuthorization()
        calendarAuthorized = await CalendarService.shared.requestAccess()
    }

    /// Adds any built-in workouts this install hasn't seen yet (so library updates ship
    /// automatically), without re-adding ones the user deleted.
    func seedTemplatesIfNeeded(_ context: ModelContext) {
        let key = "seededTemplateNames.v1"
        var seen = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        let fresh = BuiltInTemplates.all(paces).filter { !seen.contains($0.name) }
        guard !fresh.isEmpty else { return }
        fresh.forEach { context.insert(WorkoutTemplate(spec: $0, isBuiltIn: true)) }
        try? context.save()
        seen.formUnion(fresh.map(\.name))
        UserDefaults.standard.set(Array(seen), forKey: key)
    }

    /// Regenerates the built-in templates from the current paces (custom ones are untouched).
    func refreshBuiltIns(_ context: ModelContext) {
        let builtIns = (try? context.fetch(FetchDescriptor<WorkoutTemplate>(predicate: #Predicate { $0.isBuiltIn }))) ?? []
        for template in builtIns { context.delete(template) }
        insertBuiltIns(context)
    }

    private func insertBuiltIns(_ context: ModelContext) {
        BuiltInTemplates.all(paces).forEach { context.insert(WorkoutTemplate(spec: $0, isBuiltIn: true)) }
        try? context.save()
    }

    // MARK: Calendar operations

    @discardableResult
    func schedule(_ spec: WorkoutSpec, on date: Date, context: ModelContext) async -> ScheduledRun {
        let run = ScheduledRun(spec: spec, date: date)
        context.insert(run)
        run.calendarEventID = CalendarService.shared.upsert(eventID: nil, spec: spec, start: date,
                                                            duration: spec.estimate(paces: paces).seconds)
        try? context.save()
        await resyncWatch(context)
        return run
    }

    func move(_ run: ScheduledRun, to date: Date, context: ModelContext) async {
        run.date = date
        syncCalendarEvent(run)
        try? context.save()
        await resyncWatch(context)
    }

    func update(_ run: ScheduledRun, spec: WorkoutSpec, context: ModelContext) async {
        run.spec = spec
        syncCalendarEvent(run)
        try? context.save()
        await resyncWatch(context)
    }

    func delete(_ run: ScheduledRun, context: ModelContext) async {
        CalendarService.shared.remove(eventID: run.calendarEventID)
        context.delete(run)
        try? context.save()
        await resyncWatch(context)
    }

    private func syncCalendarEvent(_ run: ScheduledRun) {
        run.calendarEventID = CalendarService.shared.upsert(eventID: run.calendarEventID, spec: run.spec, start: run.date,
                                                            duration: run.spec.estimate(paces: paces).seconds)
    }

    // MARK: Watch sync

    func resyncWatch(_ context: ModelContext) async {
        guard watchAuthorized else { return }
        let today = Calendar.current.startOfDay(for: .now)
        let descriptor = FetchDescriptor<ScheduledRun>(
            predicate: #Predicate { $0.date >= today && $0.completedWorkoutID == nil },
            sortBy: [SortDescriptor(\.date)])
        let runs = (try? context.fetch(descriptor)) ?? []
        await WatchScheduler.shared.sync(runs.map { UpcomingRun(id: $0.id, spec: $0.spec.resolved(with: paces), date: $0.date) })
        let count = min(runs.count, WatchScheduler.shared.maxScheduled)
        lastSyncMessage = "\(count) upcoming workout\(count == 1 ? "" : "s") on your watch"
    }

    // MARK: Planned vs actual

    /// Links each past/today planned run to a same-day running workout from Apple Health.
    func matchCompleted(_ context: ModelContext) async {
        guard healthAuthorized else { return }
        let cal = Calendar.current
        let now = Date.now
        guard let endOfToday = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) else { return }

        let openDescriptor = FetchDescriptor<ScheduledRun>(
            predicate: #Predicate { $0.date < endOfToday && $0.completedWorkoutID == nil },
            sortBy: [SortDescriptor(\.date)])
        guard let open = try? context.fetch(openDescriptor), let earliest = open.first?.date else { return }

        let lookback = max(cal.startOfDay(for: earliest), now.addingTimeInterval(-60 * 86_400))
        guard let workouts = try? await HealthService.shared.runningWorkouts(from: lookback, to: now) else { return }

        let all = (try? context.fetch(FetchDescriptor<ScheduledRun>())) ?? []
        var used = Set(all.compactMap(\.completedWorkoutID))
        for run in open {
            guard let w = workouts
                .sorted(by: { $0.startDate < $1.startDate })
                .first(where: { cal.isDate($0.startDate, inSameDayAs: run.date) && !used.contains($0.uuid) })
            else { continue }
            run.completedWorkoutID = w.uuid
            run.completedDistance = w.distanceMeters
            run.completedDuration = w.duration
            used.insert(w.uuid)
            if run.runType == .test { testJustCompleted = true }
        }
        try? context.save()
    }

    // MARK: Lactate threshold

    /// Analyzes the last 90 days of runs. A completed threshold test is applied automatically;
    /// training-based estimates are applied only when auto-update is on and confidence ≥ medium.
    func recalculateThreshold(_ context: ModelContext) async {
        guard healthAuthorized else {
            thresholdMessage = "Allow Apple Health access in Settings so HoodaRun can analyze your runs."
            return
        }
        isEstimatingThreshold = true
        defer { isEstimatingThreshold = false }

        let all = (try? context.fetch(FetchDescriptor<ScheduledRun>())) ?? []
        let testIDs = Set(all.filter { $0.runType == .test }.compactMap(\.completedWorkoutID))
        do {
            let runs = try await HealthService.shared.thresholdRuns(testWorkoutIDs: testIDs)
            let vo2 = await HealthService.shared.latestVO2Max()
            let maxHR = maxHROverride
            let result = await Task.detached(priority: .userInitiated) {
                ThresholdEstimator.estimate(runs: runs, appleVO2Max: vo2, knownMaxHR: maxHR)
            }.value
            UserDefaults.standard.set(Date.now, forKey: ThresholdStore.lastCheckKey)

            guard let result else {
                thresholdMessage = "Not enough data yet. Record a few runs with your watch, or do the 30-min threshold test."
                return
            }
            threshold = result
            thresholdMessage = nil
            context.insert(ThresholdEstimate(result))
            try? context.save()
            if result.confidence == .high || (autoUpdateFromTraining && result.confidence >= .medium) {
                await applyThreshold(context)
            }
        } catch {
            thresholdMessage = error.localizedDescription
        }
    }

    /// Sets every training pace from the threshold. Workouts target pace zones, so the
    /// library and the upcoming runs on the watch pick up the new paces.
    func applyThreshold(_ context: ModelContext) async {
        guard let r = threshold else { return }
        paces = r.paces
        await resyncWatch(context)
    }

    /// Manual entry: a recent race or time trial.
    func useRaceResult(meters: Double, seconds: Double, label: String, context: ModelContext) async {
        guard let v = Daniels.vdot(meters: meters, seconds: seconds) else { return }
        let lt = Daniels.thresholdSecPerMile(vdot: v)
        let detail = "\(label) in \(Fmt.duration(seconds)) → VDOT \(v.formatted(.number.precision(.fractionLength(1))))"
        let result = ThresholdResult(date: .now, ltSecPerMile: lt, lthr: threshold?.lthr, maxHR: threshold?.maxHR,
                                     vdot: v, confidence: .medium, source: "\(label) race result",
                                     methods: [MethodEstimate(name: "Race result", detail: detail,
                                                              ltSecPerMile: lt, lthr: nil, confidence: .medium)],
                                     runsAnalyzed: 0)
        threshold = result
        thresholdMessage = nil
        context.insert(ThresholdEstimate(result))
        try? context.save()
        await applyThreshold(context)
    }

    /// Puts the 30-min threshold test on tomorrow at 7:00 AM (and on the watch).
    func scheduleThresholdTest(_ context: ModelContext) async -> Date {
        let cal = Calendar.current
        let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: .now)) ?? .now
        let date = cal.date(bySettingHour: 7, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        await schedule(BuiltInTemplates.thresholdTest, on: date, context: context)
        return date
    }
}

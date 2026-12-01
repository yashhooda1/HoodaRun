import Foundation
import HealthKit
import Observation
import SwiftData

struct StravaUploadRecord: Codable, Identifiable, Equatable {
    enum Status: String, Codable {
        case uploaded, duplicate, processing, failed
    }

    /// HealthKit workout UUID.
    var id: UUID
    var workoutStart: Date
    var name: String
    var status: Status
    var activityID: Int?
    var uploadID: Int?
    var message: String?
    var attempts: Int
    var updatedAt: Date

    var stravaURL: URL? {
        activityID.flatMap { URL(string: "https://www.strava.com/activities/\($0)") }
    }
}

/// Uploads finished runs to Strava, including from the background when HealthKit wakes the app.
@MainActor
@Observable
final class StravaSync {
    static let shared = StravaSync()

    var autoUpload = (UserDefaults.standard.object(forKey: "strava.autoUpload") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(autoUpload, forKey: "strava.autoUpload") }
    }
    /// Skip runs other apps (Garmin Connect, etc.) wrote to Health, so nothing gets uploaded twice.
    var appleWatchOnly = (UserDefaults.standard.object(forKey: "strava.appleWatchOnly") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(appleWatchOnly, forKey: "strava.appleWatchOnly") }
    }
    private(set) var records: [UUID: StravaUploadRecord] = StravaSync.loadLog()
    private(set) var isSyncing = false

    /// Set at launch so background uploads can find the planned workout.
    var modelContainer: ModelContainer?

    var recent: [StravaUploadRecord] { records.values.sorted { $0.workoutStart > $1.workoutStart } }

    func record(for id: UUID) -> StravaUploadRecord? { records[id] }

    // MARK: Sync

    /// Uploads runs finished since the account was connected (looking back at most 7 days).
    /// Safe to call often: HealthKit observer, app foreground, or the "Upload now" button.
    func syncNewRuns(force: Bool = false) async {
        guard autoUpload || force, let tokens = StravaClient.shared.tokens, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        await refreshProcessing()
        let since = max(tokens.connectedAt, Date.now.addingTimeInterval(-7 * 86_400))
        guard let workouts = try? await HealthService.shared.runningWorkouts(from: since, to: .now) else { return }
        for w in workouts.sorted(by: { $0.startDate < $1.startDate }) where w.endDate >= since && needsUpload(w) {
            guard await isReady(w) else { continue }
            await upload(w)
        }
    }

    private func needsUpload(_ w: HKWorkout) -> Bool {
        if appleWatchOnly && !w.isFromAppleWatch { return false }
        guard let r = records[w.uuid] else { return true }
        return r.status == .failed && r.attempts < 3
    }

    /// The watch syncs the workout first and the GPS route a little later. Wait for the
    /// route (up to 30 min) so the Strava activity gets its map.
    private func isReady(_ w: HKWorkout) async -> Bool {
        let age = Date.now.timeIntervalSince(w.endDate)
        guard age >= 60 else { return false }
        if w.isIndoor || age > 30 * 60 { return true }
        return await HealthService.shared.hasRoute(w)
    }

    @discardableResult
    func upload(_ w: HKWorkout) async -> StravaUploadRecord {
        let plan = plannedSpec(for: w)
        var rec = records[w.uuid] ?? StravaUploadRecord(id: w.uuid, workoutStart: w.startDate, name: plan?.name ?? "Run",
                                                        status: .processing, attempts: 0, updatedAt: .now)
        rec.attempts += 1
        do {
            let file = try await HealthService.shared.tcx(for: w)
            let description = await describe(w, plan: plan)
            let up = try await StravaClient.shared.upload(file: file,
                                                          fileName: "hoodarun-\(w.uuid.uuidString).tcx",
                                                          name: plan?.name,
                                                          description: description,
                                                          externalID: "hoodarun-\(w.uuid.uuidString)")
            let done = try await StravaClient.shared.waitForActivity(up)
            apply(done, to: &rec)
        } catch {
            rec.status = .failed
            rec.message = error.localizedDescription
        }
        rec.updatedAt = .now
        save(rec)
        return rec
    }

    /// Checks uploads Strava was still processing last time.
    private func refreshProcessing() async {
        for var rec in records.values where rec.status == .processing {
            guard let id = rec.uploadID, let u = try? await StravaClient.shared.uploadStatus(id) else { continue }
            apply(u, to: &rec)
            rec.updatedAt = .now
            save(rec)
        }
    }

    private func apply(_ u: StravaClient.Upload, to rec: inout StravaUploadRecord) {
        rec.uploadID = u.id
        if let activity = u.activityId {
            rec.status = .uploaded
            rec.activityID = activity
            rec.message = nil
        } else if let error = u.error, error.localizedCaseInsensitiveContains("duplicate") {
            rec.status = .duplicate
            rec.activityID = StravaClient.duplicateActivityID(error)
            rec.message = "Already on Strava"
        } else if let error = u.error {
            rec.status = .failed
            rec.message = error
        } else {
            rec.status = .processing
            rec.message = "Strava is processing"
        }
    }

    // MARK: Plan-aware naming

    private func plannedSpec(for w: HKWorkout) -> WorkoutSpec? {
        guard let container = modelContainer else { return nil }
        let ctx = ModelContext(container)
        let id: UUID? = w.uuid
        if let linked = try? ctx.fetch(FetchDescriptor<ScheduledRun>(predicate: #Predicate { $0.completedWorkoutID == id })).first {
            return linked.spec
        }
        let cal = Calendar.current
        let start = cal.startOfDay(for: w.startDate)
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start
        let sameDay = (try? ctx.fetch(FetchDescriptor<ScheduledRun>(
            predicate: #Predicate { $0.date >= start && $0.date < end && $0.completedWorkoutID == nil },
            sortBy: [SortDescriptor(\.date)]))) ?? []
        return sameDay.first?.spec
    }

    /// "6 x 800m — WU 2 mi · 6× (800m @ 5K pace + 400m) · CD 1.5 mi
    ///  Reps: 6:21, 6:18, 6:15, 6:17, 6:12, 6:09 /mi"
    private func describe(_ w: HKWorkout, plan: WorkoutSpec?) async -> String? {
        guard let plan else { return nil }
        var lines = ["\(plan.name) — \(plan.summary)"]
        let resolved = plan.resolved(with: PaceProfile.load())
        if let a = try? await HealthService.shared.analyze(w, plan: resolved) {
            let flat = resolved.flattened
            if a.laps.count == flat.count {
                let reps = zip(a.laps, flat).filter { $0.1.step.kind == .work }.compactMap { $0.0.paceSecPerMile }
                if reps.count > 1 {
                    lines.append("Reps: " + reps.map { Fmt.paceShort($0) }.joined(separator: ", ") + " /mi")
                }
            }
        }
        lines.append("Planned with HoodaRun")
        return lines.joined(separator: "\n")
    }

    // MARK: Log

    private static var logURL: URL { URL.applicationSupportDirectory.appending(path: "strava-uploads.json") }

    private static func loadLog() -> [UUID: StravaUploadRecord] {
        guard let data = try? Data(contentsOf: logURL),
              let list = try? JSONDecoder().decode([StravaUploadRecord].self, from: data) else { return [:] }
        return Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    private func save(_ rec: StravaUploadRecord) {
        records[rec.id] = rec
        try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(Array(records.values)) {
            try? data.write(to: Self.logURL, options: .atomic)
        }
    }
}

import Foundation
import SwiftData

enum SpecCodec {
    static func encode(_ spec: WorkoutSpec) -> Data { (try? JSONEncoder().encode(spec)) ?? Data() }
    static func decode(_ data: Data) -> WorkoutSpec {
        (try? JSONDecoder().decode(WorkoutSpec.self, from: data)) ?? WorkoutSpec(name: "Untitled", type: .easy, blocks: [])
    }
}

/// A reusable workout in the library.
@Model
final class WorkoutTemplate {
    @Attribute(.unique) var id: UUID
    var name: String
    var typeRaw: String
    var isBuiltIn: Bool
    var createdAt: Date
    var specData: Data

    init(spec: WorkoutSpec, isBuiltIn: Bool = false) {
        id = UUID()
        name = spec.name
        typeRaw = spec.type.rawValue
        self.isBuiltIn = isBuiltIn
        createdAt = .now
        specData = SpecCodec.encode(spec)
    }

    var runType: RunType { RunType(rawValue: typeRaw) ?? .easy }

    var spec: WorkoutSpec {
        get { SpecCodec.decode(specData) }
        set {
            specData = SpecCodec.encode(newValue)
            name = newValue.name
            typeRaw = newValue.type.rawValue
        }
    }
}

/// One lactate-threshold estimate, kept for the trend chart.
@Model
final class ThresholdEstimate {
    var date: Date
    var ltSecPerMile: Double
    var lthr: Int?
    var vdot: Double
    var confidenceRaw: Int
    var source: String

    init(_ r: ThresholdResult) {
        date = r.date
        ltSecPerMile = r.ltSecPerMile
        lthr = r.lthr
        vdot = r.vdot
        confidenceRaw = r.confidence.rawValue
        source = r.source
    }

    var confidence: Confidence { Confidence(rawValue: confidenceRaw) ?? .low }
}

/// A workout placed on the calendar. Its `id` doubles as the WorkoutKit plan id.
@Model
final class ScheduledRun {
    @Attribute(.unique) var id: UUID
    var date: Date
    var name: String
    var typeRaw: String
    var specData: Data
    var calendarEventID: String?
    var completedWorkoutID: UUID?
    var completedDistance: Double?
    var completedDuration: Double?

    init(spec: WorkoutSpec, date: Date) {
        id = UUID()
        self.date = date
        name = spec.name
        typeRaw = spec.type.rawValue
        specData = SpecCodec.encode(spec)
    }

    var runType: RunType { RunType(rawValue: typeRaw) ?? .easy }
    var isCompleted: Bool { completedWorkoutID != nil }
    var isMissed: Bool { !isCompleted && date < Calendar.current.startOfDay(for: .now) }

    var spec: WorkoutSpec {
        get { SpecCodec.decode(specData) }
        set {
            specData = SpecCodec.encode(newValue)
            name = newValue.name
            typeRaw = newValue.type.rawValue
        }
    }
}

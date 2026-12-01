import XCTest
@testable import HoodaRun

final class SplitCalculatorTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    /// 3.5 miles at a steady 8:00/mi, one sample every 10 seconds.
    private func steadyRun(miles: Double, secPerMile: Double) -> DistanceTimeline {
        let total = miles * secPerMile
        let metersPer10s = metersPerMile / secPerMile * 10
        let spans = stride(from: 0.0, to: total, by: 10).map {
            DistanceSampleSpan(start: t0.addingTimeInterval($0), end: t0.addingTimeInterval($0 + 10), meters: metersPer10s)
        }
        return DistanceTimeline(spans: spans)
    }

    func testMileSplitsAtSteadyPace() {
        let timeline = steadyRun(miles: 3.5, secPerMile: 480)
        let calc = SplitCalculator(timeline: timeline, heartRate: [], pauses: [])
        let splits = calc.distanceSplits(from: t0, to: t0.addingTimeInterval(3.5 * 480))

        XCTAssertEqual(splits.count, 4)
        for s in splits.prefix(3) {
            XCTAssertEqual(s.movingTime, 480, accuracy: 0.5)
            XCTAssertEqual(s.paceSecPerMile ?? 0, 480, accuracy: 0.5)
        }
        XCTAssertEqual(splits[3].distanceMeters, metersPerMile / 2, accuracy: 1)
    }

    func testPausesAreExcludedFromMovingTime() {
        let timeline = steadyRun(miles: 1, secPerMile: 480)
        let pause = DateInterval(start: t0.addingTimeInterval(100), duration: 60)
        let calc = SplitCalculator(timeline: timeline, heartRate: [], pauses: [pause])
        XCTAssertEqual(calc.movingTime(t0, t0.addingTimeInterval(480)), 420, accuracy: 0.01)
    }

    func testLapsUsePlannedLabelsWhenCountsMatch() {
        let spec = WorkoutSpec(name: "2x400", type: .intervals,
                               blocks: [.repeat(2, [.run(.distance(meters: 400), .pace(fastSecPerMile: 380, slowSecPerMile: 400)),
                                                    .recover(.time(seconds: 60))])])
        let timeline = steadyRun(miles: 1, secPerMile: 480)
        let calc = SplitCalculator(timeline: timeline, heartRate: [], pauses: [])
        let laps = (0..<4).map { DateInterval(start: t0.addingTimeInterval(Double($0) * 60), duration: 60) }
        let result = calc.laps(laps, planned: spec.flattened)
        XCTAssertEqual(result.map(\.label), ["Run 1/2", "Recover 1/2", "Run 2/2", "Recover 2/2"])
        XCTAssertEqual(result[0].onTarget, false)  // ran 8:00/mi vs 6:20–6:40 target
    }

    func testBuiltInLibraryIsValidAndUnique() {
        let all = BuiltInTemplates.all(PaceProfile())
        XCTAssertGreaterThanOrEqual(all.count, 60)
        XCTAssertEqual(Set(all.map(\.name)).count, all.count, "duplicate template names")
        for spec in all {
            XCTAssertTrue(spec.isValid, spec.name)
            for flat in spec.flattened {
                if case let .pace(fast, slow) = flat.step.target.resolved(PaceProfile()) {
                    XCTAssertLessThanOrEqual(fast, slow, "\(spec.name): \(flat.label)")
                }
            }
        }
    }

    func testOldSavedPacesStillDecode() throws {
        let legacy = #"{"easy":500,"marathon":412,"tempo":390,"interval":350,"repetition":330}"#.data(using: .utf8)!
        let p = try JSONDecoder().decode(PaceProfile.self, from: legacy)
        XCTAssertEqual(p.marathon, 412)
        XCTAssertEqual(p.half, PaceProfile().half)
    }

    func testEstimateUsesTargetPace() {
        let spec = WorkoutSpec(name: "Tempo", type: .tempo,
                               blocks: [.single(.run(.distance(meters: metersPerMile * 3), .pace(fastSecPerMile: 410, slowSecPerMile: 430)))])
        let est = spec.estimate(paces: PaceProfile())
        XCTAssertEqual(est.seconds, 3 * 420, accuracy: 0.5)
    }
}

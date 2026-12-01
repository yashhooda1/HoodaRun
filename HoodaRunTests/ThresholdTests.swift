import XCTest
@testable import HoodaRun

final class ThresholdTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Daniels

    func testDanielsMatchesPublishedTables() throws {
        // Daniels' Running Formula: VDOT 50 ≈ 19:57 5K, threshold ≈ 6:51/mi, marathon ≈ 3:10:49
        let v = try XCTUnwrap(Daniels.vdot(meters: 5000, seconds: 19 * 60 + 57))
        XCTAssertEqual(v, 50, accuracy: 0.3)
        XCTAssertEqual(Daniels.thresholdSecPerMile(vdot: 50), 411, accuracy: 3)
        XCTAssertEqual(Daniels.raceSeconds(meters: 42_195, vdot: 50), 3 * 3600 + 10 * 60 + 49, accuracy: 120)
    }

    func testThresholdRoundTripsThroughVDOT() {
        let v = Daniels.vdot(thresholdSecPerMile: 400)
        XCTAssertEqual(Daniels.thresholdSecPerMile(vdot: v), 400, accuracy: 0.5)
    }

    func testPacesAreOrderedForEveryAbility() {
        for v in stride(from: 30.0, through: 80.0, by: 5) {
            let p = PaceProfile(vdot: v)
            XCTAssertGreaterThan(p.easy, p.marathon, "VDOT \(v)")
            XCTAssertGreaterThan(p.marathon, p.half, "VDOT \(v)")
            XCTAssertGreaterThanOrEqual(p.half + 3, p.tempo, "VDOT \(v)")   // HM ≈ threshold for elites
            XCTAssertGreaterThanOrEqual(p.tempo, p.tenK, "VDOT \(v)")
            XCTAssertGreaterThan(p.tenK, p.interval, "VDOT \(v)")
            XCTAssertGreaterThan(p.interval, p.repetition, "VDOT \(v)")
        }
    }

    func testZoneTargetsFollowPaces() {
        let slow = PaceProfile(vdot: 40), fast = PaceProfile(vdot: 60)
        let target = StepTarget.at(.threshold)
        guard case let .pace(f1, s1) = target.resolved(slow), case let .pace(f2, s2) = target.resolved(fast) else {
            return XCTFail("zone should resolve to a pace range")
        }
        XCTAssertEqual((f1 + s1) / 2, slow.tempo)
        XCTAssertEqual((f2 + s2) / 2, fast.tempo)
    }

    func testFrielZones() {
        let z = HeartRateZones.friel(lthr: 170)
        XCTAssertEqual(z.count, 7)
        XCTAssertEqual(z[4].low, 170)          // Z5a starts at LTHR
        XCTAssertEqual(z[1].low, 145)          // 85%
    }

    // MARK: Estimator

    /// Builds a run from (minutes, sec/mi, bpm) segments with 5-second samples.
    private func run(_ segments: [(minutes: Double, secPerMile: Double, hr: Double)],
                     test: Bool = false, start: Date) -> RunRecord {
        var spans: [DistanceSampleSpan] = []
        var hr: [HRPoint] = []
        var t = start
        for seg in segments {
            let end = t.addingTimeInterval(seg.minutes * 60)
            var s = t
            while s < end {
                let e = min(s.addingTimeInterval(5), end)
                spans.append(DistanceSampleSpan(start: s, end: e, meters: metersPerMile / seg.secPerMile * e.timeIntervalSince(s)))
                hr.append(HRPoint(date: s, bpm: seg.hr))
                s = e
            }
            t = end
        }
        return RunRecord(id: UUID(), start: start, end: t, timeline: DistanceTimeline(spans: spans),
                         heartRate: HRSeries(hr), pauses: [], isThresholdTest: test)
    }

    func testBestEffortFindsTheFastWindow() throws {
        let r = run([(15, 540, 140), (30, 400, 172), (10, 560, 145)], start: t0)
        let e = try XCTUnwrap(ThresholdEstimator.bestEffort(in: r, duration: 30 * 60))
        XCTAssertEqual(e.secPerMile, 400, accuracy: 1)
        XCTAssertEqual(e.lateHR ?? 0, 172, accuracy: 0.5)
    }

    func testThresholdTestWins() throws {
        let r = run([(15, 540, 140), (30, 400, 172), (10, 560, 145)], test: true, start: t0)
        let result = try XCTUnwrap(ThresholdEstimator.estimate(runs: [r], now: t0.addingTimeInterval(86_400)))
        XCTAssertEqual(result.confidence, .high)
        XCTAssertEqual(result.source, "Threshold test")
        XCTAssertEqual(result.ltSecPerMile, 400, accuracy: 2)
        XCTAssertEqual(result.lthr, 172)
        XCTAssertEqual(result.paces.tempo, 400, accuracy: 2)
    }

    func testHeartRateFitReadsPaceAtLTHR() throws {
        // Speed rises linearly with HR: 2.6 m/s at 130 bpm → 3.933 m/s at 170 bpm
        var segs: [(minutes: Double, secPerMile: Double, hr: Double)] = [(10, 620, 120)]
        for hr in stride(from: 130.0, through: 170.0, by: 5) {
            let speed = 2.6 + (hr - 130) * (1.5 / 45)
            segs.append((6, metersPerMile / speed, hr))
        }
        let r = run(segs, start: t0)
        // Max HR 200 → no 20-min effort near threshold, so LTHR = 89% × 200 = 178
        let result = try XCTUnwrap(ThresholdEstimator.estimate(runs: [r], knownMaxHR: 200, now: t0.addingTimeInterval(3600)))
        XCTAssertEqual(result.lthr, 178)
        let m = try XCTUnwrap(result.methods.first { $0.name == "Heart rate vs pace" })
        XCTAssertEqual(try XCTUnwrap(m.ltSecPerMile), metersPerMile / (2.6 + 48 * (1.5 / 45)), accuracy: 3)
    }

    func testNoDataGivesNoEstimate() {
        XCTAssertNil(ThresholdEstimator.estimate(runs: []))
    }

    func testOldRunsAreIgnored() {
        let old = run([(15, 540, 140), (30, 400, 172)], test: true, start: t0)
        XCTAssertNil(ThresholdEstimator.estimate(runs: [old], now: t0.addingTimeInterval(120 * 86_400)))
    }
}

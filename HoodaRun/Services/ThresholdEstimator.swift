import Foundation

// Lactate threshold estimation from recorded runs. Pure Foundation (no HealthKit) so it
// runs off the main thread and is unit-testable.
//
// Methods, strongest first:
//  1. 30-min threshold test (Friel): avg pace = LT pace, avg HR of last 20 min = LTHR.
//  2. Best sustained efforts (12–60 min) → Daniels VDOT → threshold pace (88% VDOT).
//  3. Heart rate vs pace: fit speed against HR across steady minutes, read speed at LTHR.
//  4. Apple Watch cardio fitness (VO₂ max) as an approximate VDOT.
// Without a test, the methods are blended, weighted by confidence.

/// Average heart rate over any window in O(log n), via prefix sums.
struct HRSeries {
    let values: [Double]
    private let times: [Date]
    private let prefix: [Double]

    init(_ points: [HRPoint]) {
        let sorted = points.sorted { $0.date < $1.date }
        times = sorted.map(\.date)
        values = sorted.map(\.bpm)
        var p = [0.0]
        p.reserveCapacity(values.count + 1)
        for v in values { p.append(p[p.count - 1] + v) }
        prefix = p
    }

    var isEmpty: Bool { times.isEmpty }

    private func lowerBound(_ d: Date) -> Int {
        var lo = 0, hi = times.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if times[mid] < d { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    func average(_ start: Date, _ end: Date) -> Double? {
        let i = lowerBound(start), j = lowerBound(end)
        guard j > i else { return nil }
        return (prefix[j] - prefix[i]) / Double(j - i)
    }
}

/// One recorded run, reduced to what threshold estimation needs.
struct RunRecord {
    let id: UUID
    let start: Date
    let end: Date
    let timeline: DistanceTimeline
    let heartRate: HRSeries
    let pauses: [DateInterval]
    var isThresholdTest = false

    var duration: TimeInterval { end.timeIntervalSince(start) }

    func pausedTime(_ a: Date, _ b: Date) -> TimeInterval {
        pauses.reduce(0) { acc, p in acc + max(0, min(p.end, b).timeIntervalSince(max(p.start, a))) }
    }
}

struct Effort: Hashable {
    let runID: UUID
    let start: Date
    let seconds: Double
    let meters: Double
    let avgHR: Double?
    /// Average HR over the last two thirds of the window (Friel: last 20 of 30 min).
    let lateHR: Double?

    var secPerMile: Double { seconds / (meters / metersPerMile) }
    var vdot: Double? { Daniels.vdot(meters: meters, seconds: seconds) }
}

enum Confidence: Int, Codable, Comparable, CaseIterable {
    case low, medium, high

    static func < (a: Confidence, b: Confidence) -> Bool { a.rawValue < b.rawValue }

    var label: String {
        switch self {
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        }
    }

    var weight: Double {
        switch self {
        case .low: return 1
        case .medium: return 2
        case .high: return 4
        }
    }
}

struct MethodEstimate: Codable, Hashable, Identifiable {
    var id: String { name }
    let name: String
    let detail: String
    let ltSecPerMile: Double?
    let lthr: Double?
    let confidence: Confidence
}

struct ThresholdResult: Codable, Equatable {
    var date: Date
    var ltSecPerMile: Double
    var lthr: Int?
    var maxHR: Int?
    var vdot: Double
    var confidence: Confidence
    var source: String
    var methods: [MethodEstimate]
    var runsAnalyzed: Int

    /// Every training pace implied by this threshold.
    var paces: PaceProfile { PaceProfile(vdot: vdot) }
}

enum ThresholdEstimator {
    static let effortDurations: [TimeInterval] = [12, 20, 30, 45, 60].map { $0 * 60 }
    static let plausibleSpeed = 1.8...6.5   // m/s — excludes walking and GPS spikes

    // MARK: Building blocks

    /// Fastest continuous window of `duration` seconds, skipping windows with >15 s paused.
    static func bestEffort(in run: RunRecord, duration: TimeInterval, step: TimeInterval = 15) -> Effort? {
        guard run.duration >= duration, run.timeline.total > 0 else { return nil }
        var best: (start: Date, meters: Double)?
        var t = run.start
        let last = run.end.addingTimeInterval(-duration)
        while t <= last {
            let e = t.addingTimeInterval(duration)
            if run.pausedTime(t, e) <= 15 {
                let m = run.timeline.distance(at: e) - run.timeline.distance(at: t)
                if m > (best?.meters ?? 0) { best = (t, m) }
            }
            t = t.addingTimeInterval(step)
        }
        guard let b = best, plausibleSpeed.contains(b.meters / duration) else { return nil }
        let end = b.start.addingTimeInterval(duration)
        return Effort(runID: run.id, start: b.start, seconds: duration, meters: b.meters,
                      avgHR: run.heartRate.average(b.start, end),
                      lateHR: run.heartRate.average(b.start.addingTimeInterval(duration / 3), end))
    }

    /// (HR, speed) for each fully moving minute after the first 10 (HR lags at the start).
    static func hrSpeedPoints(_ run: RunRecord) -> [(hr: Double, speed: Double)] {
        guard !run.heartRate.isEmpty else { return [] }
        var out: [(hr: Double, speed: Double)] = []
        var t = run.start.addingTimeInterval(600)
        while t.addingTimeInterval(60) <= run.end {
            let e = t.addingTimeInterval(60)
            if run.pausedTime(t, e) == 0, let hr = run.heartRate.average(t, e) {
                let speed = (run.timeline.distance(at: e) - run.timeline.distance(at: t)) / 60
                if plausibleSpeed.contains(speed), (80...220).contains(hr) { out.append((hr: hr, speed: speed)) }
            }
            t = e
        }
        return out
    }

    struct Fit {
        let intercept: Double
        let slope: Double
        let r2: Double
        let minutes: Int
        let hrRange: ClosedRange<Double>
    }

    /// Bins minutes by 3 bpm, takes each bin's median speed, then weighted least squares.
    static func fitSpeedVsHR(_ points: [(hr: Double, speed: Double)], minPerBin: Int = 5) -> Fit? {
        let grouped = Dictionary(grouping: points) { Int(($0.hr / 3).rounded(.down)) }
        var bins: [(hr: Double, speed: Double, n: Double)] = []
        for pts in grouped.values where pts.count >= minPerBin {
            let speeds = pts.map { $0.speed }.sorted()
            let hr = pts.reduce(0) { $0 + $1.hr } / Double(pts.count)
            bins.append((hr: hr, speed: speeds[speeds.count / 2], n: Double(pts.count)))
        }
        guard bins.count >= 4 else { return nil }
        let sw = bins.reduce(0) { $0 + $1.n }
        let mx = bins.reduce(0) { $0 + $1.n * $1.hr } / sw
        let my = bins.reduce(0) { $0 + $1.n * $1.speed } / sw
        var sxx = 0.0, sxy = 0.0, syy = 0.0
        for b in bins {
            sxx += b.n * (b.hr - mx) * (b.hr - mx)
            sxy += b.n * (b.hr - mx) * (b.speed - my)
            syy += b.n * (b.speed - my) * (b.speed - my)
        }
        guard sxx > 0, syy > 0 else { return nil }
        let slope = sxy / sxx
        let hrs = bins.map { $0.hr }
        return Fit(intercept: my - slope * mx, slope: slope, r2: sxy * sxy / (sxx * syy),
                   minutes: Int(sw), hrRange: hrs.min()!...hrs.max()!)
    }

    /// 99.7th percentile of all run HR samples (ignores single-sample spikes).
    static func observedMaxHR(_ runs: [RunRecord]) -> Double? {
        let all = runs.flatMap(\.heartRate.values).sorted()
        guard all.count >= 300 else { return nil }
        return all[Int(Double(all.count - 1) * 0.997)]
    }

    // MARK: Estimate

    static func estimate(runs: [RunRecord], appleVO2Max: Double? = nil, knownMaxHR: Int? = nil,
                         now: Date = .now) -> ThresholdResult? {
        let recent = runs.filter { now.timeIntervalSince($0.start) <= 90 * 86_400 }
        let maxHR = knownMaxHR.map(Double.init) ?? observedMaxHR(recent)
        var methods: [MethodEstimate] = []
        var lthr: Double?
        var lthrSource = "threshold test"

        func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }

        // 1. Threshold test within the last 8 weeks
        var testPace: Double?
        let tests = recent.filter { $0.isThresholdTest && now.timeIntervalSince($0.start) <= 56 * 86_400 }
        if let test = tests.max(by: { $0.start < $1.start }), let e = bestEffort(in: test, duration: 30 * 60) {
            testPace = e.secPerMile
            lthr = e.lateHR
            methods.append(MethodEstimate(
                name: "30-min threshold test",
                detail: "\(Fmt.miles(e.meters)) mi in 30:00 on \(day(e.start))"
                    + (e.lateHR.map { " · last 20 min averaged \(Int($0.rounded())) bpm" } ?? ""),
                ltSecPerMile: e.secPerMile, lthr: e.lateHR, confidence: .high))
        }

        // 2. Best sustained efforts → VDOT
        let efforts = recent.flatMap { run in effortDurations.compactMap { bestEffort(in: run, duration: $0) } }
        if let best = efforts.max(by: { ($0.vdot ?? 0) < ($1.vdot ?? 0) }), let v = best.vdot, (20...85).contains(v) {
            let hard = { () -> Bool in
                guard let mx = maxHR, let hr = best.avgHR else { return false }
                return hr >= 0.9 * mx
            }()
            methods.append(MethodEstimate(
                name: "Best training efforts",
                detail: "Best: \(Int(best.seconds / 60)) min at \(Fmt.pace(best.secPerMile)) on \(day(best.start))"
                    + (hard ? "" : " · not a max effort, so this one runs conservative"),
                ltSecPerMile: Daniels.thresholdSecPerMile(vdot: v), lthr: nil,
                confidence: hard ? .medium : .low))
        }

        // LTHR without a test: hardest sustained effort, else 89% of max HR
        if lthr == nil, let mx = maxHR {
            let sustained = efforts.filter { $0.seconds >= 20 * 60 }.compactMap(\.lateHR).max()
            if let s = sustained, s >= 0.88 * mx {
                lthr = s
                lthrSource = "your hardest 20+ min effort"
            } else {
                lthr = 0.89 * mx
                lthrSource = "89% of max HR \(Int(mx.rounded()))"
            }
        }

        // 3. Heart rate vs pace
        if let lt = lthr, let fit = fitSpeedVsHR(recent.flatMap(hrSpeedPoints)),
           fit.slope > 0, fit.r2 >= 0.6,
           fit.hrRange.upperBound - fit.hrRange.lowerBound >= 15,
           fit.hrRange.upperBound >= lt - 15 {
            let speed = fit.intercept + fit.slope * lt
            if plausibleSpeed.contains(speed) {
                let close = fit.hrRange.upperBound >= lt - 5 && fit.r2 >= 0.8
                methods.append(MethodEstimate(
                    name: "Heart rate vs pace",
                    detail: "Pace at LTHR \(Int(lt.rounded())) bpm (\(lthrSource)), fitted over \(fit.minutes) steady minutes · R² \(fit.r2.formatted(.number.precision(.fractionLength(2))))",
                    ltSecPerMile: metersPerMile / speed, lthr: lt, confidence: close ? .medium : .low))
            }
        }

        // 4. Apple Watch cardio fitness
        if let vo2 = appleVO2Max, (20...85).contains(vo2) {
            methods.append(MethodEstimate(
                name: "Apple Watch cardio fitness",
                detail: "VO₂ max \(vo2.formatted(.number.precision(.fractionLength(1)))), used as an approximate VDOT",
                ltSecPerMile: Daniels.thresholdSecPerMile(vdot: vo2), lthr: nil, confidence: .low))
        }

        // Combine
        let lt: Double
        let confidence: Confidence
        let source: String
        if let t = testPace {
            lt = t
            confidence = .high
            source = "Threshold test"
        } else {
            let usable = methods.filter { $0.ltSecPerMile != nil }
            guard !usable.isEmpty else { return nil }
            let sw = usable.reduce(0) { $0 + $1.confidence.weight }
            let speed = usable.reduce(0) { $0 + $1.confidence.weight * metersPerMile / $1.ltSecPerMile! } / sw
            lt = metersPerMile / speed
            let paces = usable.compactMap(\.ltSecPerMile)
            let agree = usable.count >= 2 && (paces.max()! - paces.min()!) / lt <= 0.04
            confidence = max(usable.map(\.confidence).max()!, agree ? .medium : .low)
            source = usable.count == 1 ? usable[0].name : "Blend of \(usable.count) methods"
        }

        return ThresholdResult(date: now, ltSecPerMile: lt,
                               lthr: lthr.map { Int($0.rounded()) },
                               maxHR: maxHR.map { Int($0.rounded()) },
                               vdot: Daniels.vdot(thresholdSecPerMile: lt),
                               confidence: confidence, source: source,
                               methods: methods, runsAnalyzed: recent.count)
    }
}

/// Persists the latest result and settings in UserDefaults (history lives in SwiftData).
enum ThresholdStore {
    private static let resultKey = "threshold.result.v1"
    static let autoUpdateKey = "threshold.autoUpdate"
    static let maxHRKey = "threshold.maxHR"
    static let lastCheckKey = "threshold.lastCheck"

    static func load() -> ThresholdResult? {
        UserDefaults.standard.data(forKey: resultKey).flatMap { try? JSONDecoder().decode(ThresholdResult.self, from: $0) }
    }

    static func save(_ r: ThresholdResult?) {
        if let r, let data = try? JSONEncoder().encode(r) {
            UserDefaults.standard.set(data, forKey: resultKey)
        } else {
            UserDefaults.standard.removeObject(forKey: resultKey)
        }
    }

    /// True when we haven't analyzed training in the last 20 hours.
    static var isStale: Bool {
        guard let last = UserDefaults.standard.object(forKey: lastCheckKey) as? Date else { return true }
        return Date.now.timeIntervalSince(last) > 20 * 3600
    }
}

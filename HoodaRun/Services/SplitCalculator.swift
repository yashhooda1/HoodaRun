import Foundation

// Pure Foundation split math — no HealthKit, so it's unit-testable anywhere.

struct DistanceSampleSpan {
    let start: Date
    let end: Date
    let meters: Double
}

struct HRPoint {
    let date: Date
    let bpm: Double
}

struct Split: Identifiable, Hashable {
    let id = UUID()
    let index: Int
    let label: String
    let start: Date
    let end: Date
    let distanceMeters: Double
    let movingTime: TimeInterval
    let avgHR: Double?
    var target: StepTarget? = nil

    var paceSecPerMile: Double? {
        distanceMeters > 1 ? movingTime / (distanceMeters / metersPerMile) : nil
    }

    /// nil when there's no pace target; ±3s grace on either side.
    var onTarget: Bool? {
        guard case let .pace(fast, slow)? = target, let p = paceSecPerMile else { return nil }
        return p >= Double(fast) - 3 && p <= Double(slow) + 3
    }
}

/// Cumulative distance over time, built from HealthKit distance samples.
struct DistanceTimeline {
    private(set) var times: [Date] = []
    private(set) var cumulative: [Double] = []

    init(spans: [DistanceSampleSpan]) {
        var total = 0.0
        for s in spans.sorted(by: { $0.start < $1.start }) {
            let start = max(s.start, times.last ?? s.start)
            let end = max(s.end, start)
            if times.last != start {
                times.append(start); cumulative.append(total)
            }
            total += s.meters
            times.append(end); cumulative.append(total)
        }
    }

    var total: Double { cumulative.last ?? 0 }

    func distance(at date: Date) -> Double {
        guard let first = times.first, let last = times.last else { return 0 }
        if date <= first { return 0 }
        if date >= last { return total }
        var lo = 0, hi = times.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if times[mid] < date { lo = mid + 1 } else { hi = mid }
        }
        let t0 = times[lo - 1], t1 = times[lo]
        let span = t1.timeIntervalSince(t0)
        guard span > 0 else { return cumulative[lo] }
        let f = date.timeIntervalSince(t0) / span
        return cumulative[lo - 1] + f * (cumulative[lo] - cumulative[lo - 1])
    }

    func date(atDistance d: Double) -> Date? {
        guard d > 0, d <= total, !cumulative.isEmpty else { return nil }
        var lo = 0, hi = cumulative.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if cumulative[mid] < d { lo = mid + 1 } else { hi = mid }
        }
        if lo == 0 { return times[0] }
        let d0 = cumulative[lo - 1], d1 = cumulative[lo]
        guard d1 > d0 else { return times[lo] }
        let f = (d - d0) / (d1 - d0)
        return times[lo - 1].addingTimeInterval(f * times[lo].timeIntervalSince(times[lo - 1]))
    }
}

struct SplitCalculator {
    let timeline: DistanceTimeline
    let heartRate: [HRPoint]
    let pauses: [DateInterval]

    /// Elapsed time minus any pauses overlapping the range.
    func movingTime(_ start: Date, _ end: Date) -> TimeInterval {
        guard end > start else { return 0 }
        let paused = pauses.reduce(0.0) { acc, p in
            let s = max(p.start, start), e = min(p.end, end)
            return acc + max(0, e.timeIntervalSince(s))
        }
        return end.timeIntervalSince(start) - paused
    }

    func avgHR(_ start: Date, _ end: Date) -> Double? {
        let values = heartRate.filter { $0.date >= start && $0.date < end }.map(\.bpm)
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    func split(index: Int, label: String, start: Date, end: Date, target: StepTarget? = nil) -> Split {
        Split(index: index, label: label, start: start, end: end,
              distanceMeters: timeline.distance(at: end) - timeline.distance(at: start),
              movingTime: movingTime(start, end), avgHR: avgHR(start, end), target: target)
    }

    /// Auto splits every `unit` meters (default 1 mile), plus a final partial split.
    func distanceSplits(every unit: Double = metersPerMile, from start: Date, to end: Date) -> [Split] {
        var result: [Split] = []
        var prev = start
        var k = 1
        while let t = timeline.date(atDistance: Double(k) * unit), t <= end {
            result.append(split(index: k, label: "\(k)", start: prev, end: t))
            prev = t
            k += 1
        }
        let remainder = timeline.distance(at: end) - timeline.distance(at: prev)
        if remainder > unit * 0.05 {
            let label = (Double(k - 1) + remainder / unit).formatted(.number.precision(.fractionLength(2)))
            result.append(split(index: k, label: label, start: prev, end: end))
        }
        return result
    }

    /// Lap splits. When the lap count matches the planned workout, laps get the plan's
    /// labels ("Run 3/6") and pace targets so you can see planned vs actual.
    func laps(_ intervals: [DateInterval], planned: [FlatStep]?) -> [Split] {
        let plan = (planned?.count == intervals.count) ? planned : nil
        return intervals.enumerated().map { i, iv in
            split(index: i + 1,
                  label: plan?[i].label ?? "Lap \(i + 1)",
                  start: iv.start, end: iv.end,
                  target: plan?[i].step.target)
        }
    }
}

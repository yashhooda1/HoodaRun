import Foundation

/// GPS fix from the Apple Watch route.
struct RoutePoint {
    let time: Date
    let latitude: Double
    let longitude: Double
    let altitude: Double?
}

struct TrackPoint {
    var time: Date
    var latitude: Double?
    var longitude: Double?
    var altitude: Double?
    var distance: Double?
    var heartRate: Double?
}

/// Garmin Training Center XML. Strava imports the GPS, heart rate, distance and laps from it,
/// so the planned workout's reps show up as Strava laps.
enum TCXWriter {
    /// One trackpoint per GPS fix (or every `step` seconds for treadmill runs without a route).
    static func trackPoints(start: Date, end: Date, route: [RoutePoint], timeline: DistanceTimeline,
                            heartRate: HRSeries, every step: TimeInterval = 5) -> [TrackPoint] {
        let fixes = route.filter { $0.time >= start && $0.time <= end }.sorted { $0.time < $1.time }
        let times: [(Date, RoutePoint?)] = fixes.isEmpty
            ? stride(from: 0, through: end.timeIntervalSince(start), by: step).map { (start.addingTimeInterval($0), nil) }
            : fixes.map { ($0.time, $0) }
        return times.map { t, p in
            TrackPoint(time: t,
                       latitude: p?.latitude, longitude: p?.longitude, altitude: p?.altitude,
                       distance: timeline.total > 0 ? timeline.distance(at: t) : nil,
                       heartRate: heartRate.average(t.addingTimeInterval(-5), t.addingTimeInterval(5)))
        }
    }

    static func document(start: Date, end: Date, laps: [DateInterval], points: [TrackPoint],
                         timeline: DistanceTimeline, pauses: [DateInterval]) -> Data {
        let iso = ISO8601DateFormatter()
        let laps = laps.isEmpty ? [DateInterval(start: start, end: max(end, start))] : laps.sorted { $0.start < $1.start }

        var x = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        x += "<TrainingCenterDatabase xmlns=\"http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2\">"
        x += "<Activities><Activity Sport=\"Running\"><Id>\(iso.string(from: start))</Id>"

        var i = 0
        for (n, lap) in laps.enumerated() {
            // Points before the next lap starts belong to this lap (the first lap also takes any lead-in).
            let nextStart = n + 1 < laps.count ? laps[n + 1].start : Date.distantFuture
            var lapPoints: [TrackPoint] = []
            while i < points.count, points[i].time < nextStart {
                lapPoints.append(points[i])
                i += 1
            }
            let paused = pauses.reduce(0.0) { acc, p in
                acc + max(0, min(p.end, lap.end).timeIntervalSince(max(p.start, lap.start)))
            }
            let moving = max(lap.duration - paused, 0)
            let meters = max(timeline.distance(at: lap.end) - timeline.distance(at: lap.start), 0)
            let hrs = lapPoints.compactMap(\.heartRate)

            x += "<Lap StartTime=\"\(iso.string(from: lap.start))\">"
            x += "<TotalTimeSeconds>\(num(moving))</TotalTimeSeconds>"
            x += "<DistanceMeters>\(num(meters))</DistanceMeters>"
            x += "<Calories>0</Calories>"
            if let maxHR = hrs.max() {
                let avg = hrs.reduce(0, +) / Double(hrs.count)
                x += "<AverageHeartRateBpm><Value>\(Int(avg.rounded()))</Value></AverageHeartRateBpm>"
                x += "<MaximumHeartRateBpm><Value>\(Int(maxHR.rounded()))</Value></MaximumHeartRateBpm>"
            }
            x += "<Intensity>Active</Intensity><TriggerMethod>Manual</TriggerMethod><Track>"
            for p in lapPoints { x += trackpoint(p, iso) }
            x += "</Track></Lap>"
        }
        x += "</Activity></Activities></TrainingCenterDatabase>\n"
        return Data(x.utf8)
    }

    private static func trackpoint(_ p: TrackPoint, _ iso: ISO8601DateFormatter) -> String {
        var s = "<Trackpoint><Time>\(iso.string(from: p.time))</Time>"
        if let lat = p.latitude, let lon = p.longitude {
            s += "<Position><LatitudeDegrees>\(String(format: "%.7f", lat))</LatitudeDegrees>"
            s += "<LongitudeDegrees>\(String(format: "%.7f", lon))</LongitudeDegrees></Position>"
        }
        if let a = p.altitude { s += "<AltitudeMeters>\(num(a))</AltitudeMeters>" }
        if let d = p.distance { s += "<DistanceMeters>\(num(d))</DistanceMeters>" }
        if let hr = p.heartRate { s += "<HeartRateBpm><Value>\(Int(hr.rounded()))</Value></HeartRateBpm>" }
        return s + "</Trackpoint>"
    }

    private static func num(_ v: Double) -> String { String(format: "%.2f", v) }
}

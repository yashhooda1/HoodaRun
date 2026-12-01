import Foundation

/// The athlete's training paces in seconds per mile. Drives templates, presets and estimates.
struct PaceProfile: Codable, Equatable {
    var easy = 540        // 9:00/mi
    var marathon = 465    // 7:45/mi
    var half = 440        // 7:20/mi
    var tempo = 420       // 7:00/mi
    var tenK = 405        // 6:45/mi
    var interval = 390    // 6:30/mi (~5K)
    var repetition = 360  // 6:00/mi (~mile)

    private static let key = "paceProfile.v1"

    static func load() -> PaceProfile {
        guard let data = UserDefaults.standard.data(forKey: key),
              let p = try? JSONDecoder().decode(PaceProfile.self, from: data) else { return PaceProfile() }
        return p
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    /// A pace range centered on `center` (sec/mi) with ± `tolerance` seconds.
    func target(_ center: Int, _ tolerance: Int = 10) -> StepTarget {
        .pace(fastSecPerMile: center - tolerance, slowSecPerMile: center + tolerance)
    }
}

// Tolerant decoding so paces saved before a field existed still load.
extension PaceProfile {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PaceProfile()
        easy = try c.decodeIfPresent(Int.self, forKey: .easy) ?? d.easy
        marathon = try c.decodeIfPresent(Int.self, forKey: .marathon) ?? d.marathon
        half = try c.decodeIfPresent(Int.self, forKey: .half) ?? d.half
        tempo = try c.decodeIfPresent(Int.self, forKey: .tempo) ?? d.tempo
        tenK = try c.decodeIfPresent(Int.self, forKey: .tenK) ?? d.tenK
        interval = try c.decodeIfPresent(Int.self, forKey: .interval) ?? d.interval
        repetition = try c.decodeIfPresent(Int.self, forKey: .repetition) ?? d.repetition
    }
}

enum Fmt {
    static func duration(_ s: TimeInterval) -> String {
        let t = Int(s.rounded())
        let h = t / 3600, m = (t % 3600) / 60, sec = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    /// "7:30" — no unit suffix.
    static func paceShort(_ secPerMile: Double) -> String { duration(secPerMile) }

    /// "7:30/mi", or "--" when unknown.
    static func pace(_ secPerMile: Double?) -> String {
        guard let p = secPerMile, p.isFinite, p > 0 else { return "--" }
        return duration(p) + "/mi"
    }

    static func miles(_ meters: Double) -> String {
        (meters / metersPerMile).formatted(.number.precision(.fractionLength(0...2)))
    }

    /// Short distances in meters ("800m"), everything else in miles ("3.1 mi").
    static func distance(_ meters: Double) -> String {
        meters < 1500 ? "\(Int(meters.rounded()))m" : "\(miles(meters)) mi"
    }
}

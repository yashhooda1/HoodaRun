import Foundation

// MARK: - Pace zones

/// Named training intensities. Workouts target a zone; the athlete's PaceProfile turns it into a pace.
enum PaceZone: String, Codable, CaseIterable, Identifiable {
    case recovery, easy, marathon, half, threshold, tenK, fiveK, mile

    var id: String { rawValue }

    var label: String {
        switch self {
        case .recovery: return "Recovery"
        case .easy: return "Easy"
        case .marathon: return "Marathon"
        case .half: return "Half Marathon"
        case .threshold: return "Threshold (Tempo)"
        case .tenK: return "10K"
        case .fiveK: return "5K / Interval"
        case .mile: return "Mile / Rep"
        }
    }

    var short: String {
        switch self {
        case .recovery: return "Recovery"
        case .easy: return "Easy"
        case .marathon: return "MP"
        case .half: return "HM"
        case .threshold: return "Threshold"
        case .tenK: return "10K"
        case .fiveK: return "5K"
        case .mile: return "Mile"
        }
    }

    /// ± seconds per mile around the zone pace before the watch alerts.
    var tolerance: Int {
        switch self {
        case .recovery, .easy: return 30
        case .marathon, .threshold: return 8
        case .half, .tenK, .fiveK: return 6
        case .mile: return 5
        }
    }
}

extension PaceProfile {
    func pace(for zone: PaceZone) -> Int {
        switch zone {
        case .recovery: return easy + 45
        case .easy: return easy
        case .marathon: return marathon
        case .half: return half
        case .threshold: return tempo
        case .tenK: return tenK
        case .fiveK: return interval
        case .mile: return repetition
        }
    }

    /// Every training pace from a VDOT (Daniels). Threshold = 88% of VDOT,
    /// easy = 65%, race paces = Daniels' equivalent race predictions.
    init(vdot: Double) {
        self.init()
        func race(_ meters: Double) -> Int {
            Int((Daniels.raceSeconds(meters: meters, vdot: vdot) / (meters / metersPerMile)).rounded())
        }
        easy = Int(Daniels.secPerMile(vdot: vdot, intensity: 0.65).rounded())
        marathon = race(42_195)
        half = race(21_097.5)
        tempo = Int(Daniels.thresholdSecPerMile(vdot: vdot).rounded())
        tenK = race(10_000)
        interval = race(5_000)
        repetition = race(metersPerMile)
    }
}

// MARK: - Daniels / Gilbert running formula

/// Jack Daniels & Jimmy Gilbert's oxygen-cost and race-duration curves, the basis of VDOT.
enum Daniels {
    /// Oxygen cost (ml/kg/min) of running at `v` meters per minute.
    static func vo2(_ v: Double) -> Double { -4.60 + 0.182258 * v + 0.000104 * v * v }

    /// Fraction of VO2max sustainable for a race lasting `t` minutes.
    static func fraction(_ t: Double) -> Double {
        0.8 + 0.1894393 * exp(-0.012778 * t) + 0.2989558 * exp(-0.1932605 * t)
    }

    /// VDOT for a performance (race or all-out effort).
    static func vdot(meters: Double, seconds: Double) -> Double? {
        guard meters > 0, seconds > 0 else { return nil }
        let t = seconds / 60
        return vo2(meters / t) / fraction(t)
    }

    /// Speed (m/min) whose oxygen cost is `vo2`.
    static func velocity(vo2 target: Double) -> Double {
        let a = 0.000104, b = 0.182258, c = -4.60 - target
        return (-b + (b * b - 4 * a * c).squareRoot()) / (2 * a)
    }

    static func secPerMile(vdot: Double, intensity: Double) -> Double {
        metersPerMile / velocity(vo2: vdot * intensity) * 60
    }

    /// Lactate threshold pace ≈ 88% of VDOT.
    static let thresholdIntensity = 0.88

    static func thresholdSecPerMile(vdot: Double) -> Double {
        secPerMile(vdot: vdot, intensity: thresholdIntensity)
    }

    static func vdot(thresholdSecPerMile pace: Double) -> Double {
        vo2(metersPerMile / (pace / 60)) / thresholdIntensity
    }

    /// Predicted race time (seconds) for a distance at a given VDOT.
    static func raceSeconds(meters: Double, vdot: Double) -> Double {
        var lo = 1.0, hi = 1_000.0   // minutes
        for _ in 0..<80 {
            let mid = (lo + hi) / 2
            if vo2(meters / mid) / fraction(mid) > vdot { lo = mid } else { hi = mid }
        }
        return (lo + hi) / 2 * 60
    }
}

// MARK: - Heart rate zones

struct HRZoneBand: Identifiable, Hashable {
    let name: String
    let low: Int?
    let high: Int?

    var id: String { name }

    var rangeText: String {
        switch (low, high) {
        case let (nil, h?): return "< \(h + 1)"
        case let (l?, nil): return "\(l)+"
        case let (l?, h?): return "\(l)–\(h)"
        default: return "--"
        }
    }
}

enum HeartRateZones {
    /// Joe Friel's run zones as a percentage of lactate threshold heart rate.
    static func friel(lthr: Int) -> [HRZoneBand] {
        func b(_ f: Double) -> Int { Int((Double(lthr) * f).rounded()) }
        return [
            HRZoneBand(name: "Z1 Recovery", low: nil, high: b(0.85) - 1),
            HRZoneBand(name: "Z2 Aerobic", low: b(0.85), high: b(0.90) - 1),
            HRZoneBand(name: "Z3 Tempo", low: b(0.90), high: b(0.95) - 1),
            HRZoneBand(name: "Z4 Sub-threshold", low: b(0.95), high: lthr - 1),
            HRZoneBand(name: "Z5a Threshold", low: lthr, high: b(1.03) - 1),
            HRZoneBand(name: "Z5b Aerobic capacity", low: b(1.03), high: b(1.06)),
            HRZoneBand(name: "Z5c Anaerobic", low: b(1.06) + 1, high: nil)
        ]
    }
}

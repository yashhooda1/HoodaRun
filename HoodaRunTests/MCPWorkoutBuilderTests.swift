import XCTest
import HealthKit
@testable import HoodaRun

/// Workouts as the yashhooda.ai builder saves them to iCloud (Copy JSON output).
final class MCPWorkoutBuilderTests: XCTestCase {
    private let poolSwim = #"{"schema":"hooda.workouts.custom/v1","activity":"swimming","location":"indoor","display_name":"Pool swim 10x100yd","warmup":{"goal":{"type":"distance","meters":182.88},"alert":null,"display_name":null},"blocks":[{"iterations":10,"steps":[{"purpose":"work","step":{"goal":{"type":"distance","meters":91.44},"alert":null,"display_name":null}},{"purpose":"recovery","step":{"goal":{"type":"time","seconds":20},"alert":null,"display_name":null}}]}],"cooldown":{"goal":{"type":"distance","meters":182.88},"alert":null,"display_name":null},"estimated_seconds":3600,"swimming_location":"pool"}"#
    private let rowing = #"{"schema":"hooda.workouts.custom/v1","activity":"rowing","location":"indoor","display_name":"Rowing 5x500m","warmup":{"goal":{"type":"time","seconds":300},"alert":{"type":"hr_zone","zone":2},"display_name":null},"blocks":[{"iterations":5,"steps":[{"purpose":"work","step":{"goal":{"type":"distance","meters":500},"alert":{"type":"hr_zone","zone":4},"display_name":null}},{"purpose":"recovery","step":{"goal":{"type":"time","seconds":120},"alert":{"type":"hr_zone","zone":1},"display_name":null}}]}],"cooldown":{"goal":{"type":"time","seconds":300},"alert":{"type":"hr_zone","zone":1},"display_name":null},"estimated_seconds":3600}"#
    private let strength = #"{"schema":"hooda.workouts.custom/v1","activity":"traditional_strength_training","fallback_activity":"functional_strength_training","location":"indoor","display_name":"Track power \u2014 lifts + plyos","warmup":null,"cooldown":null,"estimated_seconds":2640,"blocks":[{"iterations":3,"steps":[{"purpose":"work","step":{"goal":{"type":"open"},"alert":null,"display_name":"Pogo Hops \u00b7 20 reps","load":{"type":"bodyweight"}}},{"purpose":"recovery","step":{"goal":{"type":"time","seconds":60},"alert":null,"display_name":"Rest"}}]}]}"#

    private func decode(_ s: String) throws -> MCPCustomWorkout {
        try JSONDecoder().decode(MCPCustomWorkout.self, from: Data(s.utf8))
    }

    func testBuilderWorkoutsDecode() throws {
        // Extra keys the app doesn't use (strength `load`) must not break decoding.
        XCTAssertEqual(try decode(strength).activity, "traditional_strength_training")
        XCTAssertEqual(try decode(rowing).activity, "rowing")
        XCTAssertEqual(try decode(poolSwim).swimming_location, "pool")
    }

    func testEveryBuilderActivityMaps() {
        let expected: [String: HKWorkoutActivityType] = [
            "running": .running, "traditional_strength_training": .traditionalStrengthTraining,
            "functional_strength_training": .functionalStrengthTraining, "cycling": .cycling,
            "swimming": .swimming, "elliptical": .elliptical, "cross_training": .crossTraining,
            "stair_climbing": .stairClimbing, "rowing": .rowing,
        ]
        for (name, type) in expected {
            XCTAssertEqual(MCPWorkoutBuilder.activity(name), type, name)
        }
        XCTAssertNil(MCPWorkoutBuilder.activity("curling"))
    }

    func testSwimLocationFollowsPoolOrOpenWater() throws {
        XCTAssertEqual(MCPWorkoutBuilder.location(try decode(poolSwim)), .indoor)
        let open = poolSwim.replacingOccurrences(of: #""swimming_location":"pool""#,
                                                 with: #""swimming_location":"open_water""#)
        XCTAssertEqual(MCPWorkoutBuilder.location(try decode(open)), .outdoor)
        XCTAssertEqual(MCPWorkoutBuilder.location(try decode(rowing)), .indoor)
    }

    func testTargetNamesForOpenSteps() {
        XCTAssertEqual(MCPWorkoutBuilder.targetName(MCPGoal(type: "distance", seconds: nil, meters: 91.44)), "100 yd")
        XCTAssertEqual(MCPWorkoutBuilder.targetName(MCPGoal(type: "distance", seconds: nil, meters: 500)), "500 m")
        XCTAssertEqual(MCPWorkoutBuilder.targetName(MCPGoal(type: "distance", seconds: nil, meters: 2000)), "2 km")
        XCTAssertEqual(MCPWorkoutBuilder.targetName(MCPGoal(type: "time", seconds: 300, meters: nil)), "5:00")
        XCTAssertNil(MCPWorkoutBuilder.targetName(MCPGoal(type: "open", seconds: nil, meters: nil)))
    }
}

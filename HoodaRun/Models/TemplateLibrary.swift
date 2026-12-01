import Foundation

/// The expanded workout library — modeled on a real marathon/5K training block.
/// Targets are pace zones, resolved against the athlete's PaceProfile, so the whole library
/// retunes when their threshold changes.
extension BuiltInTemplates {
    /// Joe Friel's 30-minute solo time trial. Average pace = LT pace; avg HR of the last 20 min = LTHR.
    static var thresholdTest: WorkoutSpec {
        WorkoutSpec(name: "Lactate Threshold Test (30 min)", type: .test,
                    notes: "Run 30 minutes as hard as you can hold evenly, solo, on flat ground. Your average pace for the 30 minutes and your average heart rate for the last 20 set your threshold.",
                    warmup: .warmup(.time(seconds: 15 * 60)),
                    blocks: [.single(.run(.time(seconds: 30 * 60), name: "Time trial"))],
                    cooldown: .cooldown(.time(seconds: 10 * 60)))
    }

    static func library(_ p: PaceProfile) -> [WorkoutSpec] {
        let mi = metersPerMile

        // Targets
        let easy: StepTarget = .at(.easy)
        let mp: StepTarget = .at(.marathon)
        let half: StepTarget = .at(.half)
        let tempo: StepTarget = .at(.threshold)
        let tenK: StepTarget = .at(.tenK)
        let fiveK: StepTarget = .at(.fiveK)
        let rep: StepTarget = .at(.mile)

        // Common pieces
        func miles(_ n: Double) -> StepGoal { .distance(meters: n * mi) }
        func meters(_ n: Double) -> StepGoal { .distance(meters: n) }
        func secs(_ n: Double) -> StepGoal { .time(seconds: n) }
        func mins(_ n: Double) -> StepGoal { .time(seconds: n * 60) }

        func steady(_ name: String, _ type: RunType, _ n: Double, _ target: StepTarget) -> WorkoutSpec {
            WorkoutSpec(name: name, type: type, blocks: [.single(.run(miles(n), target))])
        }
        func strides(_ n: Int) -> IntervalBlockSpec {
            .repeat(n, [.run(secs(20), name: "Stride"), .recover(secs(60))])
        }
        /// Structured session; `wu`/`cd` are warm-up/cool-down miles (0 = none).
        func session(_ name: String, _ type: RunType, wu: Double = 2,
                     _ blocks: [IntervalBlockSpec], cd: Double = 1) -> WorkoutSpec {
            WorkoutSpec(name: name, type: type,
                        warmup: wu > 0 ? .warmup(miles(wu)) : nil,
                        blocks: blocks,
                        cooldown: cd > 0 ? .cooldown(miles(cd)) : nil)
        }

        return [
            // MARK: Intervals (5K / 10K / VO2)
            session("4 x 1K @ 5K w/ 2:00 jog", .intervals,
                    [.repeat(4, [.run(meters(1000), fiveK), .jog(mins(2))])]),
            session("5 x 1K @ 5K w/ 2:00 rest", .intervals,
                    [.repeat(5, [.run(meters(1000), fiveK), .rest(mins(2))])]),
            session("5 x 1K @ 5K w/ 90s rest", .intervals,
                    [.repeat(5, [.run(meters(1000), fiveK), .rest(secs(90))])]),
            session("6 x 1K @ 5K w/ 2:00 jog", .intervals,
                    [.repeat(6, [.run(meters(1000), fiveK), .jog(mins(2))])]),
            session("8 x 1K @ 10K w/ 90s jog", .intervals,
                    [.repeat(8, [.run(meters(1000), tenK), .jog(secs(90))])]),
            session("5 x 800m w/ 2:00 jog", .intervals,
                    [.repeat(5, [.run(meters(800), .at(.fiveK, -10)), .jog(mins(2))])]),
            session("6 x 800m @ 5K–10K w/ 90s jog", .intervals,
                    [.repeat(6, [.run(meters(800), .at(.tenK, -10)),
                                 .jog(secs(90))])]),
            session("5 x (1K + 400m)", .intervals,
                    [.repeat(5, [.run(meters(1000), fiveK), .rest(secs(60)),
                                 .run(meters(400), rep), .rest(mins(2))])]),
            session("8 x 2:00 hard w/ 2:00 jog", .intervals,
                    [.repeat(8, [.run(mins(2), .at(.fiveK, -15), name: "Hard"), .jog(mins(2))])]),
            session("VO2 Max 5 x 3:00 w/ 2:00 jog", .intervals,
                    [.repeat(5, [.run(mins(3), fiveK, name: "VO2"), .jog(mins(2))])]),
            session("Ladder 400-800-1200-800-400", .intervals,
                    [.single(.run(meters(400), rep)),
                     .single(.jog(meters(200))),
                     .single(.run(meters(800), fiveK)),
                     .single(.jog(meters(400))),
                     .single(.run(meters(1200), fiveK)),
                     .single(.jog(meters(400))),
                     .single(.run(meters(800), fiveK)),
                     .single(.jog(meters(400))),
                     .single(.run(meters(400), rep))]),

            // MARK: Speed
            session("8 x 400m w/ 200m jog + 1 mi tempo", .speed,
                    [.repeat(8, [.run(meters(400), rep), .jog(meters(200))]),
                     .single(.run(miles(1), tempo, name: "Tempo"))]),
            session("2 sets of 4 x 400m (3:00 between sets)", .speed,
                    [.repeat(4, [.run(meters(400), rep), .jog(meters(200))]),
                     .single(.jog(mins(3))),
                     .repeat(4, [.run(meters(400), rep), .jog(meters(200))])]),
            session("Taper 4 x 400m w/ 60s jog", .speed, wu: 1.5,
                    [.repeat(4, [.run(meters(400), rep), .jog(secs(60))])]),
            session("8 x 200m w/ 200m jog", .speed,
                    [.repeat(8, [.run(meters(200), .at(.mile, -20)), .jog(meters(200))])]),
            session("12 x 400m w/ 60s rest", .speed,
                    [.repeat(12, [.run(meters(400), rep), .rest(secs(60))])]),
            session("8 x 60s hills w/ jog back", .speed,
                    [.repeat(8, [.run(secs(60), name: "Hill"), WorkoutStepSpec(kind: .recovery, goal: .open, name: "Jog back")])]),
            session("10 x 30s hills w/ jog back", .speed,
                    [.repeat(10, [.run(secs(30), name: "Hill"), WorkoutStepSpec(kind: .recovery, goal: .open, name: "Jog back")])]),

            // MARK: Tempo / threshold
            session("5 mi tempo", .tempo, wu: 1.5,
                    [.single(.run(miles(5), tempo, name: "Tempo"))]),
            session("2 x 10 min @ HM w/ 3:00 jog", .tempo,
                    [.repeat(2, [.run(mins(10), half), .jog(mins(3))])]),
            session("2 x 20 min @ HM w/ 5:00 jog", .tempo,
                    [.repeat(2, [.run(mins(20), half), .jog(mins(5))])]),
            session("3 x 1 mi @ HM w/ 2:00 jog", .tempo,
                    [.repeat(3, [.run(miles(1), half), .jog(mins(2))])]),
            session("3 x 2 mi @ HM w/ 3:00 jog", .tempo,
                    [.repeat(3, [.run(miles(2), half), .jog(mins(3))])]),
            session("2 x 3 mi @ HM w/ 3:00 jog", .tempo,
                    [.repeat(2, [.run(miles(3), half), .jog(mins(3))])]),
            session("Cruise 4 x 1.5 mi @ tempo w/ 90s jog", .tempo,
                    [.repeat(4, [.run(miles(1.5), tempo), .jog(secs(90))])]),
            session("Progression 6 mi (easy → MP → tempo)", .tempo, wu: 0,
                    [.single(.run(miles(2), easy, name: "Easy")),
                     .single(.run(miles(2), mp, name: "MP")),
                     .single(.run(miles(2), tempo, name: "Tempo"))]),
            session("3 x 1 mi @ tempo + 4 x 200m", .tempo,
                    [.repeat(3, [.run(miles(1), .at(.threshold, -15)), .jog(mins(2))]),
                     .repeat(4, [.run(meters(200), rep), .jog(meters(200))])]),
            session("2 x 10 min @ tempo + 4 x 200m w/ 60s jog", .tempo,
                    [.repeat(2, [.run(mins(10), tempo), .jog(mins(3))]),
                     .repeat(4, [.run(meters(200), rep), .jog(secs(60))])]),

            // MARK: Mile repeats
            session("3 x 1 mi @ MP — tune-up", .mileRepeats,
                    [.repeat(3, [.run(miles(1), mp), .jog(secs(60))])], cd: 2),
            session("5 x 1 mi @ 10K w/ 2:00 jog", .mileRepeats,
                    [.repeat(5, [.run(miles(1), tenK), .jog(mins(2))])]),
            session("6 x 1 mi @ HM w/ 60s jog", .mileRepeats,
                    [.repeat(6, [.run(miles(1), half), .jog(secs(60))])]),

            // MARK: Fartlek
            session("Fartlek 1-2-3-2-1", .fartlek, wu: 1.5,
                    [.single(.run(mins(1), tenK, name: "1:00 on")), .single(.jog(mins(1))),
                     .single(.run(mins(2), tenK, name: "2:00 on")), .single(.jog(mins(2))),
                     .single(.run(mins(3), tenK, name: "3:00 on")), .single(.jog(mins(2))),
                     .single(.run(mins(2), tenK, name: "2:00 on")), .single(.jog(mins(1))),
                     .single(.run(mins(1), tenK, name: "1:00 on"))]),
            session("Mona Fartlek", .fartlek,
                    [.repeat(2, [.run(secs(90), fiveK, name: "On"), .recover(secs(90), .at(.marathon, 30))]),
                     .repeat(4, [.run(secs(60), fiveK, name: "On"), .recover(secs(60), .at(.marathon, 30))]),
                     .repeat(4, [.run(secs(30), rep, name: "On"), .recover(secs(30), .at(.marathon, 30))]),
                     .repeat(4, [.run(secs(15), rep, name: "On"), .recover(secs(15), .at(.marathon, 30))])]),
            session("Fartlek 6 x 3:00 on / 1:00 off", .fartlek,
                    [.repeat(6, [.run(mins(3), tenK, name: "On"), .jog(mins(1))])]),

            // MARK: Long runs
            steady("Long 10 mi", .longRun, 10, easy),
            steady("Medium-long 10 mi", .longRun, 10, .at(.easy, -15)),
            steady("Long 13 mi", .longRun, 13, easy),
            steady("Long 14 mi", .longRun, 14, easy),
            steady("Long 16 mi", .longRun, 16, easy),
            steady("Long 18 mi", .longRun, 18, easy),
            WorkoutSpec(name: "Long 16 mi w/ last 5 @ MP", type: .longRun,
                        blocks: [.single(.run(miles(11), easy, name: "Easy")),
                                 .single(.run(miles(5), mp, name: "MP"))]),
            WorkoutSpec(name: "Progression Long 14 mi", type: .longRun,
                        blocks: [.single(.run(miles(8), easy, name: "Easy")),
                                 .single(.run(miles(4), .at(.marathon, 15), name: "Steady")),
                                 .single(.run(miles(2), mp, name: "MP"))]),
            WorkoutSpec(name: "Long 17 mi w/ 3 x 3 mi @ MP", type: .longRun,
                        blocks: [.single(.run(miles(3), easy, name: "Easy")),
                                 .repeat(3, [.run(miles(3), mp, name: "MP"), .run(miles(1), easy, name: "Float")]),
                                 .single(.run(miles(2), easy, name: "Easy"))]),

            // MARK: Easy / recovery / strides
            steady("Easy 3 mi", .easy, 3, easy),
            steady("Easy 6 mi", .easy, 6, easy),
            steady("Easy 7 mi", .easy, 7, easy),
            steady("Easy 8 mi", .easy, 8, easy),
            steady("Recovery 4 mi", .recovery, 4, .at(.easy, 45)),
            steady("Recovery 5 mi", .recovery, 5, .at(.easy, 45)),
            WorkoutSpec(name: "Easy 6 mi + 6x20s strides", type: .strides,
                        blocks: [.single(.run(miles(6), easy)), strides(6)]),
            WorkoutSpec(name: "Easy 7 mi + 6x20s strides", type: .strides,
                        blocks: [.single(.run(miles(7), easy)), strides(6)]),
            steady("Shakeout 3 mi", .recovery, 3, .at(.easy, 30)),
            WorkoutSpec(name: "Pre-race 2 mi + 4 strides", type: .strides,
                        blocks: [.single(.run(miles(2), easy)), strides(4)]),

            // MARK: Tests
            thresholdTest,

            // MARK: Races
            steady("Race — Marathon", .race, 26.2, mp),
            steady("Race — Half Marathon", .race, 13.1, half),
            session("Race — 10K", .race, wu: 1,
                    [.single(.run(meters(10_000), tenK, name: "Race"))]),
            session("Race — 5K", .race, wu: 1.5,
                    [.single(.run(meters(5000), fiveK, name: "Race"))])
        ]
    }
}

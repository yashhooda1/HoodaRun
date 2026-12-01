import Foundation

/// The starter library, generated from the athlete's paces.
enum BuiltInTemplates {
    static func all(_ p: PaceProfile) -> [WorkoutSpec] {
        let mi = metersPerMile
        let easy: StepTarget = .at(.easy)
        let core: [WorkoutSpec] = [
            WorkoutSpec(name: "Easy 5 mi", type: .easy,
                        blocks: [.single(.run(.distance(meters: 5 * mi), easy))]),

            WorkoutSpec(name: "Easy 4.9mi + 6x20s strides", type: .strides,
                        blocks: [
                            .single(.run(.distance(meters: 4.9 * mi), easy)),
                            .repeat(6, [.run(.time(seconds: 20), name: "Stride"),
                                        .recover(.time(seconds: 60))])
                        ]),

            WorkoutSpec(name: "Recovery 3 mi", type: .recovery,
                        blocks: [.single(.run(.distance(meters: 3 * mi), .at(.easy, 45)))]),

            WorkoutSpec(name: "Tempo 3 mi", type: .tempo,
                        warmup: .warmup(.distance(meters: 2 * mi)),
                        blocks: [.single(.run(.distance(meters: 3 * mi), .at(.threshold), name: "Tempo"))],
                        cooldown: .cooldown(.distance(meters: mi))),

            WorkoutSpec(name: "6 x 800m", type: .intervals,
                        warmup: .warmup(.distance(meters: 2 * mi)),
                        blocks: [.repeat(6, [.run(.distance(meters: 800), .at(.fiveK)),
                                             .recover(.distance(meters: 400))])],
                        cooldown: .cooldown(.distance(meters: 1.5 * mi))),

            WorkoutSpec(name: "4 x 1 mi repeats", type: .mileRepeats,
                        warmup: .warmup(.distance(meters: 2 * mi)),
                        blocks: [.repeat(4, [.run(.distance(meters: mi), .at(.threshold, -10)),
                                             .recover(.time(seconds: 120))])],
                        cooldown: .cooldown(.distance(meters: mi))),

            WorkoutSpec(name: "10 x 400m", type: .speed,
                        warmup: .warmup(.distance(meters: 2 * mi)),
                        blocks: [.repeat(10, [.run(.distance(meters: 400), .at(.mile)),
                                              .recover(.distance(meters: 200))])],
                        cooldown: .cooldown(.distance(meters: mi))),

            WorkoutSpec(name: "Fartlek 8 x 1:00", type: .fartlek,
                        warmup: .warmup(.distance(meters: 1.5 * mi)),
                        blocks: [.repeat(8, [.run(.time(seconds: 60), .at(.fiveK), name: "Surge"),
                                             .recover(.time(seconds: 60))])],
                        cooldown: .cooldown(.distance(meters: mi))),

            WorkoutSpec(name: "Long Run 12 mi", type: .longRun,
                        blocks: [.single(.run(.distance(meters: 12 * mi), easy))]),

            WorkoutSpec(name: "Long Run w/ 6 mi @ MP", type: .longRun,
                        warmup: .warmup(.distance(meters: 2 * mi)),
                        blocks: [.single(.run(.distance(meters: 6 * mi), .at(.marathon), name: "Marathon Pace"))],
                        cooldown: .cooldown(.distance(meters: 2 * mi)))
        ]
        return core + library(p)
    }
}

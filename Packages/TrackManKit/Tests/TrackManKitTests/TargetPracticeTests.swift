import XCTest
@testable import TrackManKit

final class TargetPracticeTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_797_000_000)

    private func shot(_ id: Int, _ club: String, long: Double = 0, right: Double = 0, pin: Double = 100) -> TargetShot {
        let ahead = (pin + long) / Units.yardsPerMeter, side = right / Units.yardsPerMeter
        return TargetShot(id: "s\(id)", club: club, total: hypot(ahead, side), totalSide: side)
    }

    // MARK: Round copies

    func testSessionWithARoundsShotsIsThatRound() {
        let rounds = [
            RoundCopies.Round(id: "other", date: start, carries: [150.1, 90.2]),
            RoundCopies.Round(id: "round", date: start.addingTimeInterval(1500), carries: [126.65119978144303, 125.89840187707519, 73.3]),
        ]
        XCTAssertEqual(RoundCopies.match(date: start, carries: [73.3, 126.65119978144303, 125.89840187707519], rounds: rounds), "round")
    }

    func testPracticeIsNotARound() {
        let round = RoundCopies.Round(id: "round", date: start, carries: [126.651, 125.898, 73.336])
        XCTAssertNil(RoundCopies.match(date: start, carries: [126.652, 91.2, 73.3], rounds: [round]))
        XCTAssertNil(RoundCopies.match(date: start, carries: [126.651, 1, 2], rounds: [round]), "one shot of three isn't enough")
        XCTAssertNil(RoundCopies.match(date: start, carries: [], rounds: [round]))
        XCTAssertNil(RoundCopies.match(date: start, carries: [.nan], rounds: [round]))
        XCTAssertNil(RoundCopies.match(date: start.addingTimeInterval(3 * 24 * 3600), carries: [126.651], rounds: [round]))
    }

    func testDemoHasRoundCopiesThatMatchAndPracticeThatDoesNot() throws {
        let demo = DemoData(now: start)
        let rounds = demo.scorecards.compactMap { card in
            card.date.map { date in
                RoundCopies.Round(id: card.id, date: date,
                                  carries: (card.holes ?? []).flatMap { $0.shots ?? [] }.compactMap { $0.measurement?.carry })
            }
        }
        var copies = 0
        for activity in demo.activities {
            let carries = (demo.strokes[activity.id] ?? []).compactMap { $0.measurement?.carry }
            let match = RoundCopies.match(date: try XCTUnwrap(activity.date), carries: carries, rounds: rounds)
            XCTAssertEqual(match != nil, activity.id.contains("round-copy"), activity.id)
            if match != nil { copies += 1 }
        }
        XCTAssertEqual(copies, 2)
    }

    func testRoundSwingsCountWithoutAddingPracticeDays() throws {
        XCTAssertEqual(RoundMetrics.swings(clubs: ["Driver", "56Wedge", "Putter", "Putter", nil]), 3)
        let practice = ActivitySample(id: "p", typename: "VirtualRangeSessionActivity", kind: "Virtual range", date: start, strokeCount: 31)
        let round = ActivitySample(id: "r", typename: "CoursePlayActivity", kind: "Round", date: start, strokeCount: 28)
        XCTAssertEqual(HomeMetrics.totalSwings([practice, round]), 59)
        let month = try XCTUnwrap(HomeMetrics.monthlySwings([practice], rounds: [round], endingAt: start).last)
        XCTAssertEqual(month.swings, 59)
        XCTAssertEqual(month.practiceDays, 1)
        XCTAssertEqual(HomeMetrics.monthlySwings([], rounds: [round], endingAt: start).last?.practiceDays, 0)
        XCTAssertEqual(Metrics.dailySwings([practice, round], endingAt: start).last?.byKind, ["Virtual range": 31, "Round": 28])
    }

    // MARK: Blocks

    func testBlocksFollowTheClub() {
        let shots = [shot(0, "52Wedge"), shot(1, "52Wedge"), shot(2, "8Iron"), shot(3, "52Wedge")]
        XCTAssertEqual(TargetPractice.automaticBlocks(shots).map(\.id), ["s0", "s2", "s3"])
        XCTAssertTrue(TargetPractice.automaticBlocks([]).isEmpty)
    }

    func testSplitAndJoin() {
        let shots = (0..<5).map { shot($0, "7Iron") }
        var blocks = TargetPractice.automaticBlocks(shots)
        blocks[0].pinYards = 120
        blocks = TargetPractice.split(blocks, at: "s3", shots: shots)
        XCTAssertEqual(blocks, [TargetBlock(firstShotID: "s0", pinYards: 120), TargetBlock(firstShotID: "s3")])
        XCTAssertEqual(TargetPractice.group(shots, into: blocks).map(\.shots.count), [3, 2])
        XCTAssertEqual(TargetPractice.split(blocks, at: "s3", shots: shots), blocks)
        XCTAssertEqual(TargetPractice.join(blocks, removing: "s3", shots: shots), [TargetBlock(firstShotID: "s0", pinYards: 120)])
    }

    func testShotsBeforeTheFirstBlockAreKept() {
        let shots = (0..<3).map { shot($0, "7Iron") }
        let grouped = TargetPractice.group(shots, into: [TargetBlock(firstShotID: "s1", pinYards: 100), TargetBlock(firstShotID: "gone")])
        XCTAssertEqual(grouped.map(\.block.id), ["s0", "s1"])
        XCTAssertEqual(grouped.map(\.shots.count), [1, 2])
    }

    // MARK: Misses

    func testMissesPerDistance() throws {
        let shots = [
            shot(0, "52Wedge", long: -6, right: 0), shot(1, "52Wedge", long: -20, right: 15), shot(2, "50Wedge", long: 3, right: -4),
            shot(3, "8Iron", long: 1, right: 1, pin: 150),
        ]
        let blocks = [TargetBlock(firstShotID: "s0", pinYards: 100), TargetBlock(firstShotID: "s2", pinYards: 100),
                      TargetBlock(firstShotID: "s3")]
        let summaries = TargetPractice.summaries(shots, blocks: blocks)
        XCTAssertEqual(summaries.count, 1, "the block without a pin is left out")
        let summary = try XCTUnwrap(summaries.first)
        XCTAssertEqual(summary.pinYards, 100)
        XCTAssertEqual(summary.clubs, ["52Wedge", "50Wedge"])
        XCTAssertEqual(summary.shots, 3)
        XCTAssertEqual(summary.typicalMiss, 6, accuracy: 0.001)
        XCTAssertEqual(summary.medianLong, -6, accuracy: 0.001)
        XCTAssertEqual(summary.medianRight, 0, accuracy: 0.001)
        XCTAssertEqual([summary.short, summary.long, summary.left, summary.right], [2, 1, 1, 1])
        XCTAssertEqual(summary.close, 2)
    }

    func testShotsWithoutAFinishAreLeftOut() {
        let shots = [TargetShot(id: "s0", club: "Putter", total: nil, totalSide: nil)]
        XCTAssertTrue(TargetPractice.summaries(shots, blocks: [TargetBlock(firstShotID: "s0", pinYards: 100)]).isEmpty)
    }

    func testSimulatorSessionsAreRecognized() {
        XCTAssertTrue(SimulatorTheme.isSimulator(typename: "SimulatorSessionActivity", kind: "SIMULATOR"))
        XCTAssertFalse(SimulatorTheme.isSimulator(typename: "VirtualRangeSessionActivity", kind: "VIRTUAL_RANGE"))
        // Labels pass through the same formatter as TrackMan's kinds.
        XCTAssertEqual(Metrics.kindLabel(SimulatorTheme.targetPractice.label), "Target practice")
    }
}

import Foundation

/// Two rounds over the same holes, told one hole at a time like a live match.
public struct ChallengeReplay: Sendable, Equatable {
    public struct Hole: Sendable, Equatable, Identifiable {
        public let number: Int
        public let par: Int?
        /// Strokes on this hole, less any handicap strokes when it's net.
        public let mine: Int
        public let theirs: Int
        /// How far you're ahead after this hole; negative is behind.
        public let lead: Int
        public var id: Int { number }
    }

    public let holes: [Hole]

    /// Nil when any course counts, or either round has no hole scores: then
    /// there's only a final score to show.
    public init?(_ challenge: Challenge, me: UUID, opponent: UUID) {
        guard challenge.course != nil,
              let mine = challenge.player(me)?.entry, let theirs = challenge.player(opponent)?.entry,
              let myHoles = Self.scored(mine), let theirHoles = Self.scored(theirs),
              myHoles.map(\.number) == theirHoles.map(\.number) else { return nil }
        // Either card's stroke indexes will do: it's one course. A post
        // doesn't carry them, so one of the two often has none.
        let indexes = Dictionary((myHoles + theirHoles).compactMap { hole in hole.index.map { (hole.number, $0) } },
                                 uniquingKeysWith: { first, _ in first })
        let numbers = myHoles.map(\.number)
        let net = challenge.metric == .net
        let myStrokes = Self.allocate(net ? mine.strokes ?? 0 : 0, over: numbers, indexes: indexes)
        let theirStrokes = Self.allocate(net ? theirs.strokes ?? 0 : 0, over: numbers, indexes: indexes)
        var lead = 0
        holes = zip(myHoles, theirHoles).map { a, b in
            let (x, y) = ((a.score ?? 0) - (myStrokes[a.number] ?? 0), (b.score ?? 0) - (theirStrokes[b.number] ?? 0))
            lead += y - x
            return Hole(number: a.number, par: a.par ?? b.par, mine: x, theirs: y, lead: lead)
        }
        // The cards' totals decide it. If the holes don't add up to them,
        // a replay would tell a different story from the result.
        guard let finalMine = challenge.score(mine), let finalTheirs = challenge.score(theirs),
              lead == finalTheirs - finalMine else { return nil }
    }

    /// A round's holes in order, if every one has a score.
    private static func scored(_ entry: ChallengeEntry) -> [ChallengeEntry.Hole]? {
        guard let holes = entry.holes, holes.count >= 9, holes.allSatisfy({ ($0.score ?? 0) > 0 }),
              Set(holes.map(\.number)).count == holes.count else { return nil }
        return holes.sorted { $0.number < $1.number }
    }

    /// Spreads handicap strokes over the holes, hardest first, going round
    /// again when there are more strokes than holes. A plus handicap gives
    /// them back from the easiest. Without stroke indexes they're spread evenly.
    static func allocate(_ strokes: Int, over numbers: [Int], indexes: [Int: Int]) -> [Int: Int] {
        guard !numbers.isEmpty, strokes != 0 else { return [:] }
        let count = numbers.count
        let size = abs(strokes)
        var given: [Int: Int] = [:]
        if numbers.allSatisfy({ indexes[$0] != nil }) {
            var order = numbers.sorted { (indexes[$0] ?? 0, $0) < (indexes[$1] ?? 0, $1) }
            if strokes < 0 { order.reverse() }
            for (place, number) in order.enumerated() {
                given[number] = (size / count + (place < size % count ? 1 : 0)) * strokes.signum()
            }
        } else {
            for (place, number) in numbers.enumerated() {
                given[number] = ((place + 1) * size / count - place * size / count) * strokes.signum()
            }
        }
        return given
    }

    /// "Your round is in", "You lead by 2 after 7", and the ending.
    /// `played` is how many holes have been shown.
    public func headline(after played: Int, opponent: String) -> String {
        guard played > 0, let hole = holes.prefix(played).last else { return "Your round is in" }
        if played < holes.count {
            if hole.lead == 0 { return "All square after \(hole.number)" }
            return "\(hole.lead > 0 ? "You lead" : "\(opponent) leads") by \(abs(hole.lead)) after \(hole.number)"
        }
        if hole.lead == 0 { return "Halved. Nothing in it" }
        // The last hole decided it if the winner wasn't already ahead.
        let before = holes.count > 1 ? holes[holes.count - 2].lead : 0
        let late = before * hole.lead.signum() <= 0 ? " on the last hole" : ""
        return hole.lead > 0 ? "You beat \(opponent) by \(hole.lead)\(late)" : "\(opponent) wins by \(-hole.lead)\(late)"
    }
}

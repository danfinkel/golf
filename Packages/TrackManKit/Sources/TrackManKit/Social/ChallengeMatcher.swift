import Foundation

/// Finds the round that answers a challenge. Runs on the golfer's own phone
/// after each sync: accepting was the yes, so a clear match counts by itself,
/// and only a doubtful one asks.
public enum ChallengeMatcher {
    public struct Round: Sendable, Equatable {
        /// The id on this phone.
        public let id: String
        public let holes: ChallengeHoles
        public let entry: ChallengeEntry
        /// TrackMan gives the minute a round started. Files and typed rounds
        /// often know only the day.
        public let hasExactTime: Bool

        public init(id: String, holes: ChallengeHoles, entry: ChallengeEntry, hasExactTime: Bool) {
            self.id = id
            self.holes = holes
            self.entry = entry
            self.hasExactTime = hasExactTime
        }

        /// Nil for an unfinished round, or one with no score.
        public init?(_ facts: RoundFacts) {
            guard RoundMetrics.isFinished(isCompleted: facts.isCompleted, holesPlayed: facts.holesPlayed),
                  let gross = facts.grossScore, gross > 0,
                  let holes = ChallengeHoles(holesPlayed: facts.holesPlayed, numbers: facts.holes.compactMap(\.holeNumber)) else { return nil }
            let scored = facts.holes.compactMap { hole in
                hole.holeNumber.map { ChallengeEntry.Hole(number: $0, par: hole.par, score: hole.grossScore, index: hole.strokeIndex) }
            }
            let imported = CSVImporter.isImported(facts.id)
            self.init(id: facts.id, holes: holes,
                      entry: ChallengeEntry(sourceID: PostSummaries.sourceID(forTrackManID: facts.id), playedAt: facts.date,
                                            course: facts.courseName?.trimmingCharacters(in: .whitespaces), tee: facts.teeName,
                                            gross: gross, net: facts.netScore, courseHandicap: facts.courseHandicap, toPar: facts.toPar,
                                            source: facts.id.hasPrefix(CSVImporter.roundPrefix + "typed:") ? .typed : imported ? .file : .trackman,
                                            holes: scored.isEmpty ? nil : scored),
                      hasExactTime: !imported)
        }
    }

    public enum Doubt: Sendable, Equatable {
        /// The course's name is close, but not the same.
        case courseName
        /// Nine holes, without saying which.
        case whichNine
        /// Played the day they accepted, maybe before they did.
        case sameDay
    }

    public enum Match: Sendable, Equatable {
        case counts(Round)
        case ask(Round, Doubt)
    }

    /// The first round that fits. A doubtful round asks before any later one
    /// is looked at, because the first one counts.
    /// `notThese` holds ids of rounds the golfer has said no to.
    public static func match(_ challenge: Challenge, me: UUID, rounds: [Round], notThese: Set<String> = [],
                             now: Date = Date(), calendar: Calendar = .current) -> Match? {
        guard me != challenge.targetID, let player = challenge.player(me), player.status == .accepted, player.entry == nil,
              let accepted = player.acceptedAt, now <= challenge.endsAt.addingTimeInterval(Challenge.grace) else { return nil }
        for round in rounds.sorted(by: { $0.entry.playedAt < $1.entry.playedAt }) {
            if notThese.contains(round.id) || round.entry.sourceID.map(player.removed.contains) == true { continue }
            switch fit(round, challenge: challenge, accepted: accepted, calendar: calendar) {
            case .none: continue
            case .some(.none): return .counts(round)
            case .some(.some(let doubt)): return .ask(round, doubt)
            }
        }
        return nil
    }

    /// Nil: it isn't this challenge's round. Otherwise, the doubt if any.
    private static func fit(_ round: Round, challenge: Challenge, accepted: Date, calendar: Calendar) -> Doubt?? {
        let played = round.entry.playedAt
        var doubt: Doubt?
        if round.hasExactTime {
            guard played >= accepted, played <= challenge.endsAt else { return nil }
        } else {
            guard played >= calendar.startOfDay(for: accepted),
                  calendar.startOfDay(for: played) <= challenge.endsAt else { return nil }
            if calendar.isDate(played, inSameDayAs: accepted) { doubt = .sameDay }
        }
        guard challenge.score(round.entry) != nil || (challenge.metric == .net && challenge.course != nil) else { return nil }

        guard let course = challenge.course else {
            // Any course: any nine will do for a nine.
            return round.holes.count == challenge.holes.count ? .some(doubt) : nil
        }
        if round.holes != challenge.holes {
            guard round.holes.count == challenge.holes.count, round.holes == .nine || challenge.holes == .nine else { return nil }
            doubt = .whichNine
        }
        switch CourseNames.compare(course, round.entry.course ?? "") {
        case .same: return .some(doubt)
        case .different: return nil
        case .close:
            return samePars(challenge.target?.entry?.holes, round.entry.holes) ? .some(.courseName) : nil
        }
    }

    /// False only when both cards give pars and they disagree: a club's other
    /// course, not another spelling of this one.
    private static func samePars(_ a: [ChallengeEntry.Hole]?, _ b: [ChallengeEntry.Hole]?) -> Bool {
        let pars = Dictionary((a ?? []).compactMap { hole in hole.par.map { (hole.number, $0) } }, uniquingKeysWith: { first, _ in first })
        return (b ?? []).allSatisfy { hole in hole.par == nil || pars[hole.number] == nil || pars[hole.number] == hole.par }
    }

    /// Strokes the golfer's handicap usually takes off over this many holes,
    /// from their latest round that says.
    public static func usualStrokes(_ rounds: [Round], holes: ChallengeHoles) -> Int? {
        let latest = rounds.filter { $0.entry.strokes != nil }.sorted { $0.entry.playedAt > $1.entry.playedAt }
        if let same = latest.first(where: { $0.holes.count == holes.count }) { return same.entry.strokes }
        guard let other = latest.first, let strokes = other.entry.strokes else { return nil }
        return Int((Double(strokes * holes.count) / Double(other.holes.count)).rounded())
    }
}

/// Whether two names are one course. TrackMan, Garmin and people spell them
/// differently: "Pine Hollow GC", "Pine Hollow Golf Club", "Pine Hollow".
public enum CourseNames {
    public enum Likeness: Sendable { case same, close, different }

    public static func compare(_ a: String, _ b: String) -> Likeness {
        let (x, y) = (words(a), words(b))
        guard !x.isEmpty, !y.isEmpty else { return .different }
        if x == y { return .same }
        // Words that tell courses apart. "Bethpage Black" and "Bethpage Red"
        // share one but neither holds all of the other's; "Pinehurst" and
        // "Pinehurst No. 2" might be the same, so that asks.
        let (p, q) = (Set(x).subtracting(generic), Set(y).subtracting(generic))
        guard !p.isEmpty, !q.isEmpty else { return .different }
        return p.isSubset(of: q) || q.isSubset(of: p) ? .close : .different
    }

    private static let generic: Set<String> = [
        "golf", "club", "course", "country", "links", "resort", "the", "and", "of", "at", "de", "klub", "golfklub", "no",
    ]

    static func words(_ name: String) -> [String] {
        let plain = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "ø", with: "o") // Letters of their own, not accents.
            .replacingOccurrences(of: "æ", with: "ae")
            .replacingOccurrences(of: "ß", with: "ss")
            .replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: ".", with: " ")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
        var result: [String] = []
        let parts = plain.split { !($0.isLetter || $0.isNumber) }.map { String($0).lowercased() }
        var i = 0
        while i < parts.count {
            switch (parts[i], i + 1 < parts.count ? parts[i + 1] : "") {
            case ("g", "c"): result += ["golf", "club"]; i += 2
            case ("c", "c"): result += ["country", "club"]; i += 2
            case ("gc", _): result += ["golf", "club"]; i += 1
            case ("cc", _): result += ["country", "club"]; i += 1
            case ("gcc", _): result += ["golf", "and", "country", "club"]; i += 1
            default: result.append(parts[i]); i += 1
            }
        }
        // "No.2" and "No 2" read the same; "No2" doesn't come up.
        return result
    }
}

import Foundation
import SwiftData
import TrackManKit

/// Your challenges, and the search for the rounds that answer them. After
/// every sync this looks through the rounds on the phone and puts in the one
/// that fits, so nothing on a server has to watch for it.
@MainActor
final class ChallengeStore: ObservableObject {
    /// A round that might be the one, for the golfer to settle.
    struct Question: Equatable {
        let challengeID: UUID
        let round: ChallengeMatcher.Round
        let doubt: ChallengeMatcher.Doubt
    }

    @Published private(set) var challenges: [Challenge] = []
    @Published private(set) var questions: [UUID: Question] = [:]
    /// Why a round that fits couldn't be put in, by challenge.
    @Published private(set) var problems: [UUID: String] = [:]
    @Published private(set) var isLoaded = false
    @Published private(set) var loadError: String?
    /// Results already watched: "challenge|opponent".
    @Published private var watched: Set<String>

    /// Your latest rounds without their holes, for what your handicap takes off.
    private var recent: [ChallengeMatcher.Round] = []
    private var refreshing = false
    private var refreshAgain = false

    private static let watchedKey = "challengesWatched"
    private static let notTheseKey = "challengesNotThese"

    init() {
        watched = Set(UserDefaults.standard.stringArray(forKey: Self.watchedKey) ?? [])
    }

    // MARK: What needs you

    func challenge(_ id: UUID) -> Challenge? { challenges.first { $0.id == id } }

    /// Dares waiting for an answer.
    func invitations(for me: UUID) -> [Challenge] {
        challenges.filter { $0.player(me)?.status == .invited && $0.endsAt > .now }
    }

    /// Going on now, those you still have to play first, then by deadline.
    func active(for me: UUID) -> [Challenge] {
        challenges.filter { $0.player(me)?.status == .accepted && !$0.isOver() }.sorted {
            let (a, b) = (isYourTurn($0, me: me), isYourTurn($1, me: me))
            return a != b ? a : $0.endsAt < $1.endsAt
        }
    }

    func finished(for me: UUID) -> [Challenge] {
        challenges.filter { $0.player(me)?.status == .accepted && $0.isOver() }
    }

    func isYourTurn(_ challenge: Challenge, me: UUID) -> Bool {
        guard let player = challenge.player(me) else { return false }
        return player.id != challenge.targetID && player.status == .accepted && player.entry == nil && !challenge.isOver()
    }

    /// Friends whose result against you is in but not watched yet. The
    /// golfer who set the target watches each friend; a friend watches the target.
    func unwatched(_ challenge: Challenge, me: UUID) -> [ChallengePlayer] {
        guard challenge.player(me)?.entry != nil else { return [] }
        return challenge.players.filter { player in
            player.id != me && (me == challenge.targetID || player.id == challenge.targetID)
                && challenge.outcome(for: me, against: player.id) != nil
                && !watched.contains(Self.key(challenge.id, player.id))
        }
    }

    func markWatched(_ challenge: UUID, _ opponent: UUID) {
        guard watched.insert(Self.key(challenge, opponent)).inserted else { return }
        UserDefaults.standard.set(Array(watched), forKey: Self.watchedKey)
    }

    /// The open challenge over this very post, if you've taken it on.
    func open(for post: FeedItem, me: UUID) -> Challenge? {
        guard let gross = post.roundSummary?.gross else { return nil }
        return challenges.first {
            $0.targetID == post.ownerID && $0.player(me)?.status == .accepted && !$0.isOver()
                && $0.target?.entry?.gross == gross
                && abs(($0.target?.entry?.playedAt ?? .distantPast).timeIntervalSince(post.playedAt)) < 60
        }
    }

    /// Whether your rounds carry a net score, which a net challenge needs.
    var hasNet: Bool { recent.contains { $0.entry.net != nil } }

    func goal(_ challenge: Challenge) -> Challenge.Goal? {
        challenge.goal(strokes: ChallengeMatcher.usualStrokes(recent, holes: challenge.holes))
    }

    private static func key(_ challenge: UUID, _ other: some CustomStringConvertible) -> String { "\(challenge)|\(other)" }

    // MARK: Loading

    /// Gets your challenges and puts in any round that answers one.
    func refresh(social: SocialSession, context: ModelContext, isDemo: Bool) async {
        guard !refreshing else {
            refreshAgain = true
            return
        }
        refreshing = true
        defer { refreshing = false }
        repeat {
            refreshAgain = false
            await load(social: social, context: context, isDemo: isDemo)
        } while refreshAgain
    }

    private func load(social: SocialSession, context: ModelContext, isDemo: Bool) async {
        guard !FeedAgeStore.isBlocked, let me = social.profile?.id else {
            challenges = []
            questions = [:]
            isLoaded = false
            return
        }
        do {
            challenges = try await social.challenges()
            isLoaded = true
            loadError = nil
        } catch {
            if !(error is CancellationError) { loadError = error.localizedDescription }
            return
        }
        // Sample rounds are made up, so they don't compete with real friends.
        var usesRounds = !isDemo
        #if DEBUG
        if SampleFeed.isOn { usesRounds = true }
        #endif
        recent = usesRounds ? Self.recentRounds(context) : []
        if usesRounds, await enterRounds(me: me, social: social, context: context),
           let latest = try? await social.challenges() {
            challenges = latest
        }
        await ChallengeNotifier.shared.update(challenges, me: me, social: social)
    }

    /// Returns whether anything was put in.
    private func enterRounds(me: UUID, social: SocialSession, context: ModelContext) async -> Bool {
        let waiting = challenges.filter { isYourTurn($0, me: me) }
        var asking: [UUID: Question] = [:]
        var entered = false
        defer { questions = asking }
        // A day early: files often give only the day a round was played.
        guard let since = waiting.compactMap({ $0.player(me)?.acceptedAt }).min()?.addingTimeInterval(-86_400),
              let stored = try? context.fetch(FetchDescriptor<StoredRound>(predicate: #Predicate { $0.date >= since })),
              !stored.isEmpty else { return false }
        let rounds = stored.compactMap { ChallengeMatcher.Round($0.facts) }
        let refused = Set(UserDefaults.standard.stringArray(forKey: Self.notTheseKey) ?? [])
        for challenge in waiting {
            let notThese = Set(rounds.map(\.id).filter { refused.contains(Self.key(challenge.id, $0)) })
            switch ChallengeMatcher.match(challenge, me: me, rounds: rounds, notThese: notThese) {
            case .counts(let round):
                if await enter(round, in: challenge, social: social) { entered = true }
            case .ask(let round, let doubt):
                asking[challenge.id] = Question(challengeID: challenge.id, round: round, doubt: doubt)
            case nil:
                problems[challenge.id] = nil
            }
        }
        return entered
    }

    private func enter(_ round: ChallengeMatcher.Round, in challenge: Challenge, social: SocialSession) async -> Bool {
        var entry = round.entry
        if challenge.metric == .gross {
            // Scored gross, so the handicap has no reason to leave the phone.
            entry.net = nil
            entry.courseHandicap = nil
        }
        do {
            try await social.enter(entry, in: challenge.id)
            problems[challenge.id] = nil
            return true
        } catch {
            problems[challenge.id] = error.localizedDescription
            return false
        }
    }

    /// Scores only: decoding every scorecard's shots here would be slow.
    private static func recentRounds(_ context: ModelContext) -> [ChallengeMatcher.Round] {
        var latest = FetchDescriptor<StoredRound>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        latest.fetchLimit = 40
        return ((try? context.fetch(latest)) ?? []).compactMap { round in
            guard round.isFinished, let gross = round.grossScore,
                  let holes = ChallengeHoles(holesPlayed: round.holesPlayed, numbers: []) else { return nil }
            return ChallengeMatcher.Round(id: round.id, holes: holes,
                                          entry: ChallengeEntry(playedAt: round.date, gross: gross, net: round.netScore),
                                          hasExactTime: false)
        }
    }

    // MARK: Answering "is this the one?"

    func settle(_ question: Question, counts: Bool, social: SocialSession, context: ModelContext, isDemo: Bool) async {
        if counts {
            guard let challenge = challenge(question.challengeID), await enter(question.round, in: challenge, social: social) else { return }
        } else {
            let refused = UserDefaults.standard.stringArray(forKey: Self.notTheseKey) ?? []
            UserDefaults.standard.set(refused + [Self.key(question.challengeID, question.round.id)], forKey: Self.notTheseKey)
        }
        questions[question.challengeID] = nil
        await refresh(social: social, context: context, isDemo: isDemo)
    }
}

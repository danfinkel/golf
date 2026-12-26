import Foundation

/// A course round (TrackMan scorecard). Distances are meters, as returned.
public struct Scorecard: Decodable, Sendable, Identifiable, Equatable {
    public let id: String
    public let createdAt: String?
    public let startedAt: String?
    public let course: Course?
    public let teeName: String?
    public let par: Int?
    public let numberOfHolesPlayed: Int?
    public let isCompleted: Bool?
    public let grossScore: Int?
    public let netScore: Int?
    public let toPar: Int?
    public let outScore: Int?
    public let inScore: Int?
    public let courseHcp: Double?
    public let stat: Stat?
    public let holes: [Hole]?

    /// One hole of the scorecard. Distance is meters.
    public struct Hole: Codable, Sendable, Equatable {
        public let holeNumber: Int?
        public let par: Int?
        public let strokeIndex: Int?
        public let distance: Double?
        public let grossScore: Int?
        public let putts: Int?
        public let greenInRegulation: Bool?
        public let shots: [HoleShot]?
        /// Where the pin was, when TrackMan sent it.
        public let pinPosition: Position?

        public init(holeNumber: Int?, par: Int?, strokeIndex: Int? = nil, distance: Double? = nil,
                    grossScore: Int?, putts: Int? = nil, greenInRegulation: Bool? = nil, shots: [HoleShot]? = nil,
                    pinPosition: Position? = nil) {
            self.holeNumber = holeNumber
            self.par = par
            self.strokeIndex = strokeIndex
            self.distance = distance
            self.grossScore = grossScore
            self.putts = putts
            self.greenInRegulation = greenInRegulation
            self.shots = shots
            self.pinPosition = pinPosition
        }
    }

    /// A spot on a course, meters. Which axis is height isn't documented, so
    /// use positions only for the distance between them.
    public struct Position: Codable, Sendable, Equatable {
        public let x: Double?
        public let y: Double?
        public let z: Double?

        public init(x: Double?, y: Double?, z: Double?) {
            self.x = x
            self.y = y
            self.z = z
        }

        /// Meters in a straight line; nil when either spot is incomplete.
        func distance(to other: Position) -> Double? {
            guard let x, let y, let z, let ox = other.x, let oy = other.y, let oz = other.z else { return nil }
            return ((x - ox) * (x - ox) + (y - oy) * (y - oy) + (z - oz) * (z - oz)).squareRoot()
        }
    }

    /// One shot on a course hole. Distances are meters, speeds m/s.
    public struct HoleShot: Codable, Sendable, Equatable {
        public let shotNumber: Int?
        public let club: String?
        public let launchLie: String?
        public let finalLie: String?
        public let shotResult: String?
        public let total: Double?
        /// Where the ball was hit from and where it stopped, when TrackMan
        /// sent them. After a penalty the next shot starts from the drop.
        public let launchPosition: Position?
        public let finalPosition: Position?
        public let measurement: Measurement?

        public struct Measurement: Codable, Sendable, Equatable {
            public let clubSpeed: Double?
            public let ballSpeed: Double?
            public let launchAngle: Double?
            public let spinRate: Double?
            public let carry: Double?
            public let total: Double?
            public let carrySide: Double?
            public let curve: Double?
            public let distanceFromPin: Double?
            // Club delivery and extra ball data. Nil when TrackMan didn't
            // measure them or rejected the fields (see `Queries.courseRounds`).
            public let clubPath: Double?
            public let faceAngle: Double?
            public let faceToPath: Double?
            public let attackAngle: Double?
            public let dynamicLoft: Double?
            public let smashFactor: Double?
            public let launchDirection: Double?
            public let spinAxis: Double?
            public let maxHeight: Double?
            /// Where the ball met the face, meters from center (toe and
            /// high positive). Only when TrackMan tracked the club head.
            public let impactOffset: Double?
            public let impactHeight: Double?

            public init(clubSpeed: Double? = nil, ballSpeed: Double? = nil, launchAngle: Double? = nil, spinRate: Double? = nil,
                        carry: Double? = nil, total: Double? = nil, carrySide: Double? = nil, curve: Double? = nil, distanceFromPin: Double? = nil,
                        clubPath: Double? = nil, faceAngle: Double? = nil, faceToPath: Double? = nil, attackAngle: Double? = nil,
                        dynamicLoft: Double? = nil, smashFactor: Double? = nil, launchDirection: Double? = nil,
                        spinAxis: Double? = nil, maxHeight: Double? = nil,
                        impactOffset: Double? = nil, impactHeight: Double? = nil) {
                self.clubSpeed = clubSpeed
                self.ballSpeed = ballSpeed
                self.launchAngle = launchAngle
                self.spinRate = spinRate
                self.carry = carry
                self.total = total
                self.carrySide = carrySide
                self.curve = curve
                self.distanceFromPin = distanceFromPin
                self.clubPath = clubPath
                self.faceAngle = faceAngle
                self.faceToPath = faceToPath
                self.attackAngle = attackAngle
                self.dynamicLoft = dynamicLoft
                self.smashFactor = smashFactor
                self.launchDirection = launchDirection
                self.spinAxis = spinAxis
                self.maxHeight = maxHeight
                self.impactOffset = impactOffset
                self.impactHeight = impactHeight
            }
        }

        /// Where this shot hit the face, when TrackMan measured it.
        public var strike: FaceStrike? {
            FaceStrike(impactOffset: measurement?.impactOffset, impactHeight: measurement?.impactHeight)
        }

        public init(shotNumber: Int?, club: String?, launchLie: String? = nil, finalLie: String? = nil,
                    shotResult: String? = nil, total: Double? = nil,
                    launchPosition: Position? = nil, finalPosition: Position? = nil, measurement: Measurement? = nil) {
            self.shotNumber = shotNumber
            self.club = club
            self.launchLie = launchLie
            self.finalLie = finalLie
            self.shotResult = shotResult
            self.total = total
            self.launchPosition = launchPosition
            self.finalPosition = finalPosition
            self.measurement = measurement
        }
    }

    public struct Course: Decodable, Sendable, Equatable {
        public let displayName: String?
    }

    public struct Stat: Decodable, Sendable, Equatable {
        public let driveAverage: Double?
        public let driveMax: Double?
        /// Meters per second.
        public let highestBallSpeed: Double?
        /// Tee shots that finished in the fairway, left of it, or right of it.
        public let fairwayHitFairway: Int?
        public let fairwayHitLeft: Int?
        public let fairwayHitRight: Int?
        public let greenInRegulation: Int?
        public let numberOfPutts: Int?
        public let eagles: Int?
        public let birdies: Int?
        public let pars: Int?
        public let bogeys: Int?
        public let doubleBogeys: Int?
        public let tripleBogeysOrWorse: Int?
    }

    public var date: Date? { TrackManDate.parse(startedAt) ?? TrackManDate.parse(createdAt) }
}

/// A practice or play activity. Only sessions with shots carry strokeCount.
public struct Activity: Decodable, Sendable, Identifiable, Equatable {
    public let typename: String
    public let id: String
    public let kind: String?
    public let time: String?
    public let strokeCount: Int?

    enum CodingKeys: String, CodingKey {
        case typename = "__typename"
        case id, kind, time, strokeCount
    }

    public init(typename: String, id: String, kind: String?, time: String?, strokeCount: Int?) {
        self.typename = typename
        self.id = id
        self.kind = kind
        self.time = time
        self.strokeCount = strokeCount
    }

    public var date: Date? { TrackManDate.parse(time) }
}

public struct ActivityPage: Decodable, Sendable {
    public let totalCount: Int?
    public let pageInfo: PageInfo?
    public let items: [Activity]

    public struct PageInfo: Decodable, Sendable {
        public let hasNextPage: Bool?
    }
}

/// One shot from a practice session. Speeds are m/s, distances meters,
/// angles degrees, spin rpm, as TrackMan returns them.
public struct Stroke: Decodable, Sendable, Equatable {
    public let time: String?
    public let club: String?
    public let measurement: Measurement?

    public struct Measurement: Decodable, Sendable, Equatable {
        public let clubSpeed: Double?
        public let ballSpeed: Double?
        public let smashFactor: Double?
        public let attackAngle: Double?
        public let clubPath: Double?
        public let faceAngle: Double?
        public let launchAngle: Double?
        public let spinRate: Double?
        public let carry: Double?
        public let total: Double?
        public let carrySide: Double?
        public let maxHeight: Double?
        public let faceToPath: Double?
        public let launchDirection: Double?
        public let spinAxis: Double?
        public let totalSide: Double?
        // Requested only once the schema confirms them; nil until then.
        public let dynamicLoft: Double?
        public let curve: Double?
        public let impactOffset: Double?
        public let impactHeight: Double?
    }

    public var date: Date? { TrackManDate.parse(time) }
}

/// One entry of the player's handicap history.
public struct HandicapRecord: Decodable, Sendable, Equatable, Identifiable {
    public let id: String
    public let createdAt: String?
    public let hcpNew: Double?
    public let hcpOld: Double?
    public let scoreDifferential: Double?
    public let isInAvg: Bool?

    public init(id: String, createdAt: String?, hcpNew: Double?, hcpOld: Double? = nil, scoreDifferential: Double? = nil, isInAvg: Bool? = nil) {
        self.id = id
        self.createdAt = createdAt
        self.hcpNew = hcpNew
        self.hcpOld = hcpOld
        self.scoreDifferential = scoreDifferential
        self.isInAvg = isInAvg
    }

    public var date: Date? { TrackManDate.parse(createdAt) }
}

struct HandicapHistoryResponse: Decodable {
    let me: Me
    struct Me: Decodable { let hcp: Hcp? }
    struct Hcp: Decodable { let playerHistory: Page? }
    struct Page: Decodable { let items: [HandicapRecord]? }
}

struct HandicapResponse: Decodable {
    let me: Me
    struct Me: Decodable { let hcp: Hcp? }
    struct Hcp: Decodable { let currentHcp: Double? }
}

struct SessionStrokesResponse: Decodable {
    let node: Node?
    struct Node: Decodable { let strokes: [Stroke]? }
}

struct CourseRoundsResponse: Decodable {
    let me: Me
    struct Me: Decodable { let scorecards: ScorecardList }
}

/// The POC handled `scorecards` as either a list or an `{ items }` page, so
/// both shapes are accepted here too.
struct ScorecardList: Decodable {
    let items: [Scorecard]

    enum CodingKeys: String, CodingKey { case items }

    init(from decoder: Decoder) throws {
        if let list = try? decoder.singleValueContainer().decode([Scorecard].self) {
            items = list
        } else {
            items = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent([Scorecard].self, forKey: .items) ?? []
        }
    }
}

struct ActivitiesResponse: Decodable {
    let me: Me
    struct Me: Decodable { let activities: ActivityPage }
}

/// Typed access to the TrackMan queries the app uses.
public struct TrackManAPI: Sendable {
    let client: GraphQLClient

    public init(client: GraphQLClient) { self.client = client }

    /// Rounds with shot-level club data when TrackMan serves it. If the
    /// richer query is rejected (an unknown field fails the whole query),
    /// asks again without the club fields so rounds still sync.
    public func scorecards(skip: Int, take: Int) async throws -> [Scorecard] {
        try await scorecardsReportingClubFields(skip: skip, take: take).cards
    }

    /// The same, also saying why TrackMan rejected the club fields, if it did.
    public func scorecardsReportingClubFields(skip: Int, take: Int) async throws -> (cards: [Scorecard], clubFieldsRejection: String?) {
        let variables: [String: any Sendable] = ["skip": skip, "take": take]
        // Richest first: shot positions, strike location and club data, then
        // without positions, then club data alone, then the plain rounds. Each drop costs one request, only
        // when TrackMan rejects a field.
        let attempts = [Queries.courseRoundsWithPositions, Queries.courseRoundsWithStrike, Queries.courseRounds, Queries.courseRoundsBasic]
        var firstError: APIError?
        var latestRejection: APIError?
        for (index, operation) in attempts.enumerated() {
            do {
                let cards = try await client.execute(operation, variables: variables, as: CourseRoundsResponse.self)
                    .me.scorecards.items
                // Only losing the club fields is worth reporting (that's the
                // rejection just before the plain query); strike location
                // is a bonus.
                let lostClubFields = index == attempts.count - 1
                return (cards, lostClubFields ? latestRejection.map(Self.describe) : nil)
            } catch let error as APIError {
                // If a plainer query fails for another reason, or the
                // plainest fails too, the fields weren't the problem:
                // report the first error, which is the real one.
                guard Self.isRejectedQuery(error), index < attempts.count - 1 else { throw firstError ?? error }
                if firstError == nil { firstError = error }
                latestRejection = error
            }
        }
        throw firstError ?? APIError.emptyData
    }

    static func describe(_ error: APIError) -> String {
        switch error {
        case .graphQL(let messages): return messages.joined(separator: "; ")
        case .http(let status, let body): return "HTTP \(status): \(body)"
        case .emptyData: return "empty response"
        }
    }

    /// A query TrackMan refused to run: a GraphQL error, or HTTP 400, which
    /// some GraphQL servers use for validation errors.
    static func isRejectedQuery(_ error: APIError) -> Bool {
        switch error {
        case .graphQL: return true
        case .http(let status, _): return status == 400
        case .emptyData: return false
        }
    }

    public func activities(skip: Int, take: Int) async throws -> [Activity] {
        try await client.execute(Queries.activities, variables: ["skip": skip, "take": take], as: ActivitiesResponse.self)
            .me.activities.items
    }

    /// The player's TrackMan handicap, or nil if none is set.
    public func handicap() async throws -> Double? {
        try await client.execute(Queries.handicap, variables: [:], as: HandicapResponse.self).me.hcp?.currentHcp
    }

    /// One page of handicap history, newest first.
    /// If TrackMan rejects the paging arguments, the first page falls back
    /// to the unpaged query and later pages come back empty.
    public func handicapHistory(skip: Int, take: Int) async throws -> [HandicapRecord] {
        do {
            return try await client.execute(Queries.handicapHistory, variables: ["skip": skip, "take": take], as: HandicapHistoryResponse.self)
                .me.hcp?.playerHistory?.items ?? []
        } catch APIError.graphQL(_) {
            guard skip == 0 else { return [] }
            return try await client.execute(Queries.handicapHistoryAll, variables: [:], as: HandicapHistoryResponse.self)
                .me.hcp?.playerHistory?.items ?? []
        }
    }

    /// The shots of one practice session; empty for activities without shots.
    public func strokes(activityID: String) async throws -> [Stroke] {
        try await client.execute(Queries.sessionStrokes, variables: ["id": activityID], as: SessionStrokesResponse.self)
            .node?.strokes ?? []
    }
}

import Foundation

/// Made-up TrackMan history for demo mode: about four months of rounds,
/// practice sessions and handicap updates for a mid-handicap golfer who is
/// slowly improving. Built from the same TrackMan types a sync downloads,
/// so every page computes its numbers exactly as it does for real data.
///
/// The data is deterministic for a given `seed` and `now`, and every date
/// falls before `now`, so the time filters (Last 5, 1M, 3M) all have data.
public struct DemoData: Sendable {
    public let scorecards: [Scorecard]
    public let activities: [Activity]
    /// Each practice session's shots, by activity id.
    public let strokes: [String: [Stroke]]
    /// Handicap history, newest first, as TrackMan returns it.
    public let handicapHistory: [HandicapRecord]
    public let currentHandicap: Double

    /// Ids of demo rounds and sessions start with this, so they can never
    /// collide with TrackMan's base64 ids.
    public static let idPrefix = "demo-"

    public static let courseName = "Sample Pines Golf Club"

    public init(now: Date = Date(), seed: UInt64 = 2026) {
        var generator = DemoGenerator(now: now, seed: seed)
        let built = generator.build()
        scorecards = built.scorecards
        activities = built.activities
        strokes = built.strokes
        handicapHistory = built.handicapHistory
        currentHandicap = built.currentHandicap
    }
}

// MARK: - Generator

/// A small, fast, seedable random source (SplitMix64), so demo data is the
/// same on every launch and in tests.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform in [0, 1).
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }

    mutating func uniform(_ low: Double, _ high: Double) -> Double { low + (high - low) * unit() }

    /// Normal, by Box–Muller.
    mutating func normal(_ mean: Double, _ sd: Double) -> Double {
        let u1 = max(unit(), 1e-12)
        let u2 = unit()
        return mean + sd * (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }

    mutating func chance(_ probability: Double) -> Bool { unit() < probability }
}

/// Typical numbers for one club, for a 12-handicap golfer. Yards, mph,
/// degrees, rpm.
struct DemoClub {
    let name: String
    let carry: Double
    let clubSpeed: Double
    let smash: Double
    let launch: Double
    let spin: Double
    let height: Double
    let roll: Double
    let attack: Double
    let loft: Double

    static let bag: [DemoClub] = [
        DemoClub(name: "Driver", carry: 228, clubSpeed: 100, smash: 1.46, launch: 12.5, spin: 2750, height: 31, roll: 20, attack: -0.5, loft: 14),
        DemoClub(name: "3Wood", carry: 208, clubSpeed: 94, smash: 1.44, launch: 11.5, spin: 3600, height: 29, roll: 14, attack: -2, loft: 15),
        DemoClub(name: "4Hybrid", carry: 188, clubSpeed: 88, smash: 1.40, launch: 13, spin: 4300, height: 28, roll: 9, attack: -2.5, loft: 19),
        DemoClub(name: "5Iron", carry: 174, clubSpeed: 85, smash: 1.36, launch: 13.5, spin: 5100, height: 29, roll: 7, attack: -3, loft: 20),
        DemoClub(name: "6Iron", carry: 164, clubSpeed: 83, smash: 1.35, launch: 15, spin: 5800, height: 29, roll: 6, attack: -3.3, loft: 22),
        DemoClub(name: "7Iron", carry: 153, clubSpeed: 80, smash: 1.33, launch: 16.5, spin: 6600, height: 29, roll: 5, attack: -3.6, loft: 25),
        DemoClub(name: "8Iron", carry: 141, clubSpeed: 78, smash: 1.31, launch: 18.5, spin: 7400, height: 28, roll: 4, attack: -4, loft: 28),
        DemoClub(name: "9Iron", carry: 129, clubSpeed: 75, smash: 1.28, launch: 21, spin: 8200, height: 27, roll: 3, attack: -4.3, loft: 32),
        DemoClub(name: "PitchingWedge", carry: 116, clubSpeed: 72, smash: 1.24, launch: 24, spin: 8900, height: 26, roll: 2, attack: -4.6, loft: 36),
        DemoClub(name: "GapWedge", carry: 102, clubSpeed: 69, smash: 1.20, launch: 27, spin: 9400, height: 24, roll: 2, attack: -4.8, loft: 41),
        DemoClub(name: "SandWedge", carry: 86, clubSpeed: 66, smash: 1.15, launch: 30, spin: 9800, height: 22, roll: 1, attack: -5, loft: 46),
    ]

    static func named(_ name: String) -> DemoClub { bag.first { $0.name == name } ?? bag[5] }

    /// The club a golfer would hit for a full shot of about `yards`.
    static func forDistance(_ yards: Double) -> DemoClub {
        // Irons and wedges only from the fairway; woods only when far out.
        let choices = bag.filter { $0.name != "Driver" }
        return choices.min { abs($0.carry + $0.roll - yards) < abs($1.carry + $1.roll - yards) } ?? bag[5]
    }
}

/// One simulated full swing, in TrackMan's SI units.
struct DemoSwing {
    let values: [String: Double]
    /// Carry and total in yards, and carry side in yards (right positive).
    let carryYards: Double
    let totalYards: Double
    let sideYards: Double
}

struct DemoGenerator {
    let now: Date
    var random: SeededRandom
    let calendar: Calendar

    private static let metersPerYard = 0.9144
    private static let mps = 0.44704 // m/s per mph

    init(now: Date, seed: UInt64) {
        self.now = now
        random = SeededRandom(seed: seed)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        self.calendar = calendar
    }

    private static let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private func timestamp(_ date: Date) -> String { Self.formatter.string(from: date) }

    /// A local time on the day `daysAgo` before today.
    private func day(_ daysAgo: Int, hour: Int, minute: Int) -> Date {
        let today = calendar.startOfDay(for: now)
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today
        let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        // Today's sessions must already have happened.
        return min(date, now.addingTimeInterval(-3600))
    }

    // MARK: Swings

    /// One full swing with `club`. `skill` runs 0 (four months ago) to 1
    /// (today): strike and face control improve a little over that time.
    mutating func swing(_ club: DemoClub, skill: Double, effort: Double = 1) -> DemoSwing {
        let clubSpeed = random.normal(club.clubSpeed * (0.98 + 0.02 * skill) * effort, 1.8)
        // Off-center strikes cost ball speed.
        let offset = random.normal(0.003 - 0.002 * skill, 0.013 - 0.003 * skill) // meters, toe positive
        let height = random.normal(-0.002, 0.008)
        let miss = min(1, (abs(offset) + abs(height)) / 0.03)
        let smash = max(1.0, club.smash - 0.12 * miss + random.normal(0, 0.012))
        let ballSpeed = clubSpeed * smash
        // A slight out-to-in path and a face a touch open to it: a fade.
        let path = random.normal(-1.8 + 0.8 * skill, 2.2)
        let face = path + random.normal(1.6 - 0.6 * skill, 2.4 - 0.6 * skill)
        let faceToPath = face - path
        let launchDirection = 0.8 * face + 0.2 * path
        let launch = random.normal(club.launch, 1.2)
        let spin = max(1500, random.normal(club.spin, club.spin * 0.07))
        // Carry is set for a typical strike (about half the miss above, on
        // average), so the median shot carries the club's stated distance and
        // centered strikes go a little further.
        let typicalSmash = club.smash - 0.06
        let speedRatio = ballSpeed / (club.clubSpeed * typicalSmash)
        let carry = max(10, club.carry * pow(speedRatio, 1.6) * effort + random.normal(0, 2.5))
        let total = carry + max(0, random.normal(club.roll, club.roll * 0.3 + 1))
        // Start line plus curve from face to path, both in yards.
        let startSide = carry * sin(launchDirection * .pi / 180)
        let curve = carry * 0.012 * faceToPath * (club.name == "Driver" ? 1.4 : 1)
        let carrySide = startSide + curve
        let totalSide = carrySide * total / carry
        let attack = random.normal(club.attack, 1.0)
        let dynamicLoft = random.normal(club.loft + 2, 1.5)
        let maxHeight = max(5, random.normal(club.height, 2.5))
        let spinAxis = faceToPath * 2.6 + random.normal(0, 1.5)

        let m = Self.metersPerYard
        let values: [String: Double] = [
            "clubSpeed": clubSpeed * Self.mps,
            "ballSpeed": ballSpeed * Self.mps,
            "smashFactor": smash,
            "attackAngle": attack,
            "clubPath": path,
            "faceAngle": face,
            "faceToPath": faceToPath,
            "dynamicLoft": dynamicLoft,
            "launchAngle": launch,
            "launchDirection": launchDirection,
            "spinRate": spin,
            "spinAxis": spinAxis,
            "carry": carry * m,
            "total": total * m,
            "carrySide": carrySide * m,
            "totalSide": totalSide * m,
            "curve": curve * m,
            "maxHeight": maxHeight * m,
            "impactOffset": offset,
            "impactHeight": height,
        ]
        return DemoSwing(values: values, carryYards: carry, totalYards: total, sideYards: carrySide)
    }

    // MARK: Practice

    /// A practice session's plan: clubs and how many balls with each.
    private static let sessionPlans: [[(String, Int)]] = [
        [("SandWedge", 6), ("PitchingWedge", 8), ("7Iron", 15), ("5Iron", 8), ("Driver", 12)],
        [("GapWedge", 8), ("9Iron", 10), ("7Iron", 12), ("4Hybrid", 8), ("3Wood", 6), ("Driver", 10)],
        [("PitchingWedge", 10), ("8Iron", 12), ("6Iron", 12), ("Driver", 15)],
        [("SandWedge", 8), ("GapWedge", 8), ("PitchingWedge", 8), ("9Iron", 8), ("8Iron", 8), ("7Iron", 8)],
        [("7Iron", 20), ("Driver", 20), ("PitchingWedge", 10)],
    ]

    mutating func practiceSession(index: Int, date: Date, skill: Double) -> (Activity, [Stroke]) {
        let id = "\(DemoData.idPrefix)session-\(index)"
        let plan = Self.sessionPlans[index % Self.sessionPlans.count]
        var strokes: [Stroke] = []
        var time = date.addingTimeInterval(120)
        for (clubName, count) in plan {
            let club = DemoClub.named(clubName)
            for _ in 0..<count {
                let hit = swing(club, skill: skill)
                strokes.append(Self.stroke(time: timestamp(time), club: club.name, values: hit.values))
                time = time.addingTimeInterval(random.uniform(35, 75))
            }
        }
        let simulator = index % 6 == 5
        let activity = Activity(
            typename: simulator ? "SimulatorSessionActivity" : "VirtualRangeSessionActivity",
            id: id,
            kind: simulator ? "SIMULATOR" : "VIRTUAL_RANGE",
            time: timestamp(date),
            strokeCount: strokes.count
        )
        return (activity, strokes)
    }

    static func stroke(time: String, club: String, values: [String: Double]) -> Stroke {
        let json: [String: Any] = ["time": time, "club": club, "measurement": values]
        return decode(Stroke.self, from: json)
    }

    // MARK: Rounds

    /// The demo course: par 72, about 6,400 yards from the white tees.
    static let layout: [(par: Int, yards: Double, index: Int)] = [
        (4, 385, 7), (5, 512, 11), (3, 168, 15), (4, 402, 1), (4, 356, 13),
        (3, 192, 9), (5, 538, 3), (4, 371, 17), (4, 420, 5),
        (4, 395, 8), (3, 155, 18), (5, 505, 12), (4, 410, 2), (4, 342, 16),
        (4, 388, 6), (3, 205, 10), (5, 525, 14), (4, 430, 4),
    ]

    private struct ShotPlan {
        var club: String
        var from: String
        var to: String
        var leftYards: Double
        var travelledYards: Double
        var values: [String: Double]?
    }

    /// Plays one hole, shot by shot, from the tee to the cup.
    private mutating func playHole(par: Int, yards: Double, skill: Double) -> [ShotPlan] {
        var shots: [ShotPlan] = []
        var left = yards
        var lie = "Tee"

        // Full shots until within 40 yards or on the green.
        while lie != "Green" && left > 40 && shots.count < 8 {
            let fromTee = lie == "Tee"
            let club: DemoClub
            if fromTee && par >= 4 {
                club = DemoClub.named("Driver")
            } else if left > 235 {
                club = DemoClub.named(lie == "Fairway" ? "3Wood" : "4Hybrid")
            } else {
                club = DemoClub.forDistance(left)
            }
            // From the rough or sand the ball comes out shorter.
            let effort = lie == "Rough" ? 0.92 : lie == "Bunker" ? 0.8 : 1
            let hit = swing(club, skill: skill, effort: effort)
            let travelled = min(hit.totalYards, left + random.uniform(-4, 6))
            let reachable = left <= club.carry + club.roll + 15
            var next: String
            var remaining: Double
            if reachable {
                // An approach at the green: hit it, or miss nearby.
                let greenChance = max(0.15, min(0.7, 0.72 - (left - 90) / 220)) + 0.1 * skill
                    - (lie == "Rough" ? 0.12 : 0) - (lie == "Bunker" ? 0.2 : 0)
                if random.chance(greenChance) {
                    next = "Green"
                    remaining = max(1.2, left * random.uniform(0.035, 0.11) + abs(hit.sideYards) * 0.25)
                } else {
                    next = random.chance(0.2) ? "Bunker" : "Rough"
                    remaining = min(random.uniform(6, 32), left * 0.6)
                }
            } else {
                remaining = max(30, left - travelled)
                if fromTee && par >= 4 {
                    // Tee shot: fairway, left or right rough, fairway bunker, or water.
                    let roll = random.unit()
                    let fairway = 0.48 + 0.1 * skill
                    if roll < fairway { next = "Fairway" }
                    else if roll < fairway + 0.2 { next = "Rough" }
                    else if roll < 0.94 { next = "Rough" }
                    else if roll < 0.975 { next = "Bunker" }
                    else { next = "Water" }
                } else {
                    next = random.chance(0.7) ? "Fairway" : "Rough"
                }
            }
            shots.append(ShotPlan(club: club.name, from: lie, to: next, leftYards: remaining,
                                  travelledYards: max(1, left - remaining), values: hit.values))
            if next == "Water" {
                // Penalty stroke, then a drop from about where it went in.
                // TrackMan lists no shot for the penalty itself.
                lie = "Rough"
                shots.append(ShotPlan(club: "", from: "", to: "", leftYards: remaining, travelledYards: 0, values: nil))
            } else {
                lie = next
            }
            left = remaining
        }

        // Short game: chip or pitch onto the green.
        var chips = 0
        while lie != "Green" && chips < 3 {
            chips += 1
            let onGreen = random.chance(lie == "Bunker" ? 0.75 : 0.9)
            let spot = onGreen ? max(0.8, random.uniform(2.0, 6.0) + left * random.uniform(0, 0.15)) : random.uniform(3, 10)
            let remaining = min(spot, max(0.8, left * 0.8))
            let club = left > 25 ? "GapWedge" : "SandWedge"
            shots.append(ShotPlan(club: club, from: lie, to: onGreen ? "Green" : "Rough", leftYards: remaining,
                                  travelledYards: max(1, left - remaining), values: nil))
            lie = onGreen ? "Green" : "Rough"
            left = remaining
        }

        // Putts.
        var feet = left * 3
        var putts = 0
        while putts < 4 {
            putts += 1
            let make: Double
            switch feet {
            case ..<3: make = 0.96
            case ..<6: make = 0.7
            case ..<10: make = 0.42
            case ..<20: make = 0.17
            case ..<35: make = 0.07
            default: make = 0.03
            }
            if putts == 4 || random.chance(make + 0.03 * skill) {
                shots.append(ShotPlan(club: "Putter", from: "Green", to: "Hole", leftYards: 0,
                                      travelledYards: feet / 3, values: nil))
                break
            }
            let leftFeet = min(max(0.6, feet * random.uniform(0.04, 0.16) + random.uniform(0.3, 2.0)), max(0.5, feet * 0.8))
            shots.append(ShotPlan(club: "Putter", from: "Green", to: "Green", leftYards: leftFeet / 3,
                                  travelledYards: max(0.3, (feet - leftFeet) / 3), values: nil))
            feet = leftFeet
        }
        return shots
    }

    mutating func round(index: Int, date: Date, skill: Double, courseHandicap: Double) -> [String: Any] {
        let m = Self.metersPerYard
        var holes: [[String: Any]] = []
        var gross = 0, out = 0, inScore = 0, putts = 0, gir = 0
        var fairwayHit = 0, fairwayLeft = 0, fairwayRight = 0
        var counts = [Int](repeating: 0, count: 5) // eagle or better, birdie, par, bogey, double
        var worse = 0
        var drives: [Double] = []
        var topBallSpeed = 0.0
        for (number, hole) in Self.layout.enumerated() {
            let plan = playHole(par: hole.par, yards: hole.yards, skill: skill)
            let score = plan.count
            var shotNumber = 0
            var strokesTaken = 0
            var shotsJSON: [[String: Any]] = []
            var reachedGreenAt: Int?
            var holePutts = 0
            for shot in plan {
                strokesTaken += 1
                // The penalty stroke: counted in the score, not listed as a
                // shot. The ball that finished in the water carries it.
                guard !shot.club.isEmpty else { continue }
                shotNumber += 1
                if shot.club == "Putter" { holePutts += 1 }
                if shot.to == "Green" || shot.to == "Hole", reachedGreenAt == nil { reachedGreenAt = strokesTaken }
                var measurement: [String: Any] = ["distanceFromPin": shot.leftYards * m]
                if let values = shot.values {
                    for (key, value) in values { measurement[key] = value }
                    topBallSpeed = max(topBallSpeed, values["ballSpeed"] ?? 0)
                }
                // Where the ball finished, measured along the line to the pin.
                measurement["total"] = shot.travelledYards * m
                shotsJSON.append([
                    "shotNumber": shotNumber,
                    "club": shot.club,
                    "launchLie": shot.from,
                    "finalLie": shot.to,
                    "total": shot.travelledYards * m,
                    "measurement": measurement,
                ])
            }
            if hole.par >= 4, let tee = plan.first {
                drives.append(tee.travelledYards)
                switch tee.to {
                case "Fairway": fairwayHit += 1
                default:
                    // Misses split a bit more to the right, as a fade does.
                    if (tee.values?["carrySide"] ?? 0) < 0 { fairwayLeft += 1 } else { fairwayRight += 1 }
                }
            }
            let hitGreen = (reachedGreenAt ?? 99) <= hole.par - 2
            if hitGreen { gir += 1 }
            gross += score
            if number < 9 { out += score } else { inScore += score }
            putts += holePutts
            switch score - hole.par {
            case ...(-2): counts[0] += 1
            case -1: counts[1] += 1
            case 0: counts[2] += 1
            case 1: counts[3] += 1
            case 2: counts[4] += 1
            default: worse += 1
            }
            holes.append([
                "holeNumber": number + 1,
                "par": hole.par,
                "strokeIndex": hole.index,
                "distance": hole.yards * m,
                "grossScore": score,
                "putts": holePutts,
                "greenInRegulation": hitGreen,
                "shots": shotsJSON,
            ])
        }
        let par = Self.layout.reduce(0) { $0 + $1.par }
        let driveAverage = drives.isEmpty ? 0 : drives.reduce(0, +) / Double(drives.count)
        return [
            "id": "\(DemoData.idPrefix)round-\(index)",
            "createdAt": timestamp(date),
            "startedAt": timestamp(date),
            "course": ["displayName": DemoData.courseName],
            "teeName": "White",
            "par": par,
            "numberOfHolesPlayed": 18,
            "isCompleted": true,
            "grossScore": gross,
            "netScore": gross - Int(courseHandicap.rounded()),
            "toPar": gross - par,
            "outScore": out,
            "inScore": inScore,
            "courseHcp": courseHandicap.rounded(),
            "stat": [
                "driveAverage": driveAverage * m,
                "driveMax": (drives.max() ?? 0) * m,
                "highestBallSpeed": topBallSpeed,
                "fairwayHitFairway": fairwayHit,
                "fairwayHitLeft": fairwayLeft,
                "fairwayHitRight": fairwayRight,
                "greenInRegulation": gir,
                "numberOfPutts": putts,
                "eagles": counts[0],
                "birdies": counts[1],
                "pars": counts[2],
                "bogeys": counts[3],
                "doubleBogeys": counts[4],
                "tripleBogeysOrWorse": worse,
            ] as [String: Any],
            "holes": holes,
        ]
    }

    // MARK: Everything

    struct Built {
        var scorecards: [Scorecard]
        var activities: [Activity]
        var strokes: [String: [Stroke]]
        var handicapHistory: [HandicapRecord]
        var currentHandicap: Double
    }

    mutating func build() -> Built {
        let span = 120 // days of history
        var activities: [Activity] = []
        var strokes: [String: [Stroke]] = [:]
        var cards: [[String: Any]] = []
        var history: [HandicapRecord] = []

        // Practice two or three times a week, more often lately, and the day
        // before yesterday and yesterday so the streak tile has something.
        var sessionIndex = 0
        var daysAgo = span
        while daysAgo >= 1 {
            let skill = Double(span - daysAgo) / Double(span)
            let date = day(daysAgo, hour: Int(random.uniform(7, 19)), minute: Int(random.uniform(0, 59)))
            let (activity, shots) = practiceSession(index: sessionIndex, date: date, skill: skill)
            activities.append(activity)
            strokes[activity.id] = shots
            sessionIndex += 1
            let gap = daysAgo <= 3 ? 1 : Int(random.uniform(skill > 0.6 ? 1 : 2, skill > 0.6 ? 4 : 5))
            daysAgo -= gap
        }

        // A round about every six days, with the handicap easing down.
        var handicap = 15.2
        var roundIndex = 0
        daysAgo = span - 2
        while daysAgo >= 2 {
            let skill = Double(span - daysAgo) / Double(span)
            let date = day(daysAgo, hour: Int(random.uniform(7, 14)), minute: Int(random.uniform(0, 59)))
            let courseHandicap = (handicap * 128 / 113 + 71.2 - 72).rounded()
            let card = round(index: roundIndex, date: date, skill: skill, courseHandicap: courseHandicap)
            cards.append(card)
            let gross = card["grossScore"] as? Int ?? 90
            let differential = ((Double(gross) - 71.2) * 113 / 128 * 10).rounded() / 10
            let previous = handicap
            // Most rounds nudge the index toward the recent form.
            let target = 15.2 - 3.0 * skill
            handicap = ((0.7 * handicap + 0.3 * min(differential, target + 2)) * 10).rounded() / 10
            history.append(HandicapRecord(id: "\(DemoData.idPrefix)hcp-\(roundIndex)", createdAt: timestamp(date.addingTimeInterval(4 * 3600)),
                                          hcpNew: handicap, hcpOld: previous, scoreDifferential: differential))
            roundIndex += 1
            daysAgo -= Int(random.uniform(4, 9))
        }

        // Like TrackMan: the latest rounds also come back as "Simulator"
        // sessions with the same shots. Only measured swings are included.
        for card in cards.suffix(2) {
            let id = "\(DemoData.idPrefix)round-copy-\(card["id"] as? String ?? "")"
            let shots = (card["holes"] as? [[String: Any]] ?? []).flatMap { $0["shots"] as? [[String: Any]] ?? [] }
            let copy = shots.compactMap { shot -> Stroke? in
                guard let club = shot["club"] as? String, let values = shot["measurement"] as? [String: Double],
                      values["carry"] != nil else { return nil }
                return Self.stroke(time: card["startedAt"] as? String ?? "", club: club, values: values)
            }
            activities.append(Activity(typename: "SimulatorSessionActivity", id: id, kind: "SIMULATOR",
                                       time: card["startedAt"] as? String, strokeCount: copy.count))
            strokes[id] = copy
        }
        activities.sort { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }

        // Like TrackMan: the best 8 differentials of the latest 20 rounds.
        let inAverage = Set(history.suffix(20)
            .sorted { ($0.scoreDifferential ?? .infinity) < ($1.scoreDifferential ?? .infinity) }
            .prefix(8).map(\.id))
        history = history.map {
            HandicapRecord(id: $0.id, createdAt: $0.createdAt, hcpNew: $0.hcpNew, hcpOld: $0.hcpOld,
                           scoreDifferential: $0.scoreDifferential, isInAvg: inAverage.contains($0.id))
        }

        let scorecards = cards.map { Self.decode(Scorecard.self, from: $0) }
        return Built(
            scorecards: scorecards.reversed(),
            activities: activities.reversed(),
            strokes: strokes,
            handicapHistory: history.reversed(),
            currentHandicap: handicap
        )
    }

    /// Builds TrackMan types from JSON-shaped dictionaries, the same way a
    /// sync decodes them.
    static func decode<T: Decodable>(_ type: T.Type, from object: Any) -> T {
        do {
            let data = try JSONSerialization.data(withJSONObject: object)
            return try JSONDecoder().decode(type, from: data)
        } catch {
            preconditionFailure("Demo data doesn't decode as \(type): \(error)")
        }
    }
}

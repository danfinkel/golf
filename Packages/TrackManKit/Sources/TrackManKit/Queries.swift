import Foundation

/// Queries ported from the Python POC (trackman_scraper.py, course_play.py).
public enum Queries {
    /// Everything `courseRoundsWithStrike` asks for, plus where each shot
    /// started and finished and where the pin was.
    public static let courseRoundsWithPositions = GraphQLOperation(name: "CourseRounds", query: courseRoundsQuery(measurement: shotMeasurementFields + clubDeliveryFields + strikeFields, positions: true))

    /// Course rounds with club delivery and where the ball met the face.
    /// If TrackMan rejects the strike fields, `TrackManAPI` falls back to
    /// `courseRounds`, then to `courseRoundsBasic`.
    public static let courseRoundsWithStrike = GraphQLOperation(name: "CourseRounds", query: courseRoundsQuery(measurement: shotMeasurementFields + clubDeliveryFields + strikeFields))

    /// Course rounds with every hole and shot. Shot measurements ask for
    /// club delivery too; if TrackMan rejects those fields, `TrackManAPI`
    /// falls back to `courseRoundsBasic`.
    public static let courseRounds = GraphQLOperation(name: "CourseRounds", query: courseRoundsQuery(measurement: shotMeasurementFields + clubDeliveryFields))

    /// The same rounds without club delivery numbers on shots.
    public static let courseRoundsBasic = GraphQLOperation(name: "CourseRounds", query: courseRoundsQuery(measurement: shotMeasurementFields))

    static let shotMeasurementFields = ["clubSpeed", "ballSpeed", "launchAngle", "spinRate", "carry", "total", "carrySide", "curve", "distanceFromPin"]
    static let clubDeliveryFields = ["clubPath", "faceAngle", "faceToPath", "attackAngle", "dynamicLoft", "smashFactor",
                                     "launchDirection", "spinAxis", "maxHeight"]
    static let strikeFields = ["impactOffset", "impactHeight"]

    static func courseRoundsQuery(measurement fields: [String], positions: Bool = false) -> String {
        // Indented to sit under `measurement {` once the literal strips its 4 spaces.
        let measurement = fields.map { "            " + $0 }.joined(separator: "\n")
        let pin = positions ? "\n        pinPosition { x y z }" : ""
        let ends = positions ? "\n          launchPosition { x y z }\n          finalPosition { x y z }" : ""
        return """
    query CourseRounds($skip: Int, $take: Int) {
      me {
        scorecards(skip: $skip, take: $take) {
          id
          createdAt
          startedAt
          course { displayName }
          teeName
          par
          numberOfHolesPlayed
          isCompleted
          grossScore
          netScore
          toPar
          outScore
          inScore
          courseHcp
          stat {
            driveAverage
            driveMax
            highestBallSpeed
            fairwayHitFairway
            fairwayHitLeft
            fairwayHitRight
            greenInRegulation
            numberOfPutts
            eagles
            birdies
            pars
            bogeys
            doubleBogeys
            tripleBogeysOrWorse
          }
          holes {
            holeNumber
            par
            strokeIndex
            distance
            grossScore
            putts
            greenInRegulation\(pin)
            shots {
              shotNumber
              club
              launchLie
              finalLie
              shotResult
              total\(ends)
              measurement {
    \(measurement)
              }
            }
          }
        }
      }
    }
    """
    }

    public static let activities = GraphQLOperation(name: "Activities", query: """
    query Activities($skip: Int, $take: Int) {
      me {
        activities(skip: $skip, take: $take, includeHidden: false) {
          totalCount
          pageInfo { hasNextPage }
          items {
            __typename
            id
            kind
            time
            ... on SessionActivity { strokeCount }
            ... on VirtualRangeSessionActivity { strokeCount }
            ... on PerformancePuttingSessionActivity { strokeCount }
            ... on SimulatorSessionActivity { strokeCount }
            ... on ShotAnalysisSessionActivity { strokeCount }
            ... on TracySessionActivity { strokeCount }
            ... on MapMyBagSessionActivity { strokeCount }
          }
        }
      }
    }
    """)

    /// The player's current TrackMan handicap.
    public static let handicap = GraphQLOperation(name: "Handicap", query: """
    query Handicap {
      me {
        hcp { currentHcp }
      }
    }
    """)

    /// Handicap records, newest first: one per eligible round.
    /// `isInAvg` marks the ones the current handicap is averaged from.
    public static let handicapHistory = GraphQLOperation(name: "HandicapHistory", query: """
    query HandicapHistory($skip: Int, $take: Int) {
      me {
        hcp {
          playerHistory(skip: $skip, take: $take) {
            items {
              id
              createdAt
              hcpNew
              hcpOld
              scoreDifferential
              isInAvg
            }
          }
        }
      }
    }
    """)

    /// The same history without paging arguments, for servers that reject them.
    public static let handicapHistoryAll = GraphQLOperation(name: "HandicapHistoryAll", query: """
    query HandicapHistoryAll {
      me {
        hcp {
          playerHistory {
            items {
              id
              createdAt
              hcpNew
              hcpOld
              scoreDifferential
              isInAvg
            }
          }
        }
      }
    }
    """)

    /// Every stroke of one practice session, by the activity's node id.
    public static let sessionStrokes = GraphQLOperation(name: "SessionStrokes", query: """
    query SessionStrokes($id: ID!) {
      node(id: $id) {
        __typename
        ... on SessionActivityInterface {
          strokes {
            time
            club
            measurement {
              clubSpeed
              ballSpeed
              smashFactor
              attackAngle
              clubPath
              faceAngle
              launchAngle
              spinRate
              carry
              total
              carrySide
              maxHeight
              faceToPath
              launchDirection
              spinAxis
              totalSide
              dynamicLoft
              curve
              impactOffset
              impactHeight
            }
          }
        }
      }
    }
    """)
}

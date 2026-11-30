import Foundation

/// The deep dive's building blocks behind a text interface, so the
/// on-device model can call them as tools. Every number the model sees comes
/// from here; it chooses what to look at and explains the result.
public struct ShotToolkit: Sendable {
    public let shots: [ShotRecord]

    public init(shots: [ShotRecord]) { self.shots = shots }

    public struct ClubCount: Sendable, Equatable {
        public let club: String
        public let shots: Int
    }

    public var clubs: [ClubCount] {
        Dictionary(grouping: shots, by: \.club)
            .map { ClubCount(club: $0.key, shots: $0.value.count) }
            .sorted { ($0.shots, $1.club) > ($1.shots, $0.club) }
    }

    /// Metric ids the model may use, for its schema.
    public static var metricIDs: [String] { ShotMetric.allCases.map(\.rawValue) }

    /// Accepts an id ("clubPath") or label ("Club path"), any case.
    public static func metric(named name: String) -> ShotMetric? {
        let key = name.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: " ", with: "")
        return ShotMetric.allCases.first {
            $0.rawValue.lowercased() == key || $0.label.lowercased().replacingOccurrences(of: " ", with: "") == key
        }
    }

    /// Resolves a club name loosely ("7 iron", "7Iron", "driver"); empty or
    /// "all" means every club. Nil when nothing matches.
    public func club(named name: String) -> String?? {
        let key = name.lowercased().replacingOccurrences(of: " ", with: "")
        if key.isEmpty || key == "all" || key == "allclubs" { return .some(nil) }
        if let match = clubs.first(where: { $0.club.lowercased().replacingOccurrences(of: " ", with: "") == key }) {
            return .some(match.club)
        }
        return nil
    }

    public func shots(club: String?) -> [ShotRecord] {
        club.map { name in shots.filter { $0.club == name } } ?? shots
    }

    /// The context the model starts with: clubs and which metrics exist.
    public var overview: String {
        let clubList = clubs.map { "\($0.club) (\($0.shots))" }.joined(separator: ", ")
        let available = Analysis.available(shots)
        let metrics = ShotMetric.allCases.filter(available.contains)
            .map { "\($0.rawValue) = \($0.label)\($0.unit.isEmpty ? "" : " in \($0.unit)")" }
            .joined(separator: "; ")
        let sessions = Set(shots.map(\.sessionID)).count
        return "\(shots.count) shots from \(sessions) sessions. Clubs (shots): \(clubList). Metrics measured: \(metrics)."
    }

    private func resolve(_ metricName: String, _ clubName: String) -> Result<(ShotMetric, [ShotRecord], String), ToolkitError> {
        guard let metric = Self.metric(named: metricName) else { return .failure(.unknownMetric(metricName)) }
        guard let club = club(named: clubName) else { return .failure(.unknownClub(clubName)) }
        return .success((metric, shots(club: club), club.map(ClubMetrics.label) ?? "all clubs"))
    }

    /// Summary statistics for one metric.
    public func describe(metric metricName: String, club clubName: String) -> String {
        switch resolve(metricName, clubName) {
        case .failure(let error): return error.message
        case .success(let (metric, selected, clubLabel)):
            guard let s = Analysis.stats(selected, metric) else { return "No \(metric.label.lowercased()) measured for \(clubLabel)." }
            return "\(metric.label), \(clubLabel), \(s.count) shots: average \(metric.format(s.mean)), median \(metric.format(s.median)), "
                + "middle 80% \(metric.format(s.p10)) to \(metric.format(s.p90)), standard deviation \(metric.format(s.standardDeviation)), "
                + "range \(metric.format(s.min)) to \(metric.format(s.max))."
        }
    }

    /// How two metrics move together.
    public func relate(x xName: String, y yName: String, club clubName: String) -> String {
        guard let x = Self.metric(named: xName) else { return ToolkitError.unknownMetric(xName).message }
        switch resolve(yName, clubName) {
        case .failure(let error): return error.message
        case .success(let (y, selected, clubLabel)):
            let r = Analysis.relationship(selected, x: x, y: y)
            guard let correlation = r.correlation, let slope = r.slope else {
                return "Not enough shots with both \(x.label.lowercased()) and \(y.label.lowercased()) for \(clubLabel) (\(r.points.count))."
            }
            let perUnit = y.format(slope)
            return "\(y.label) vs \(x.label), \(clubLabel), \(r.points.count) shots: correlation r = \(correlation.formatted(.number.precision(.fractionLength(2)))) "
                + "(\(PracticeVsCourse.strength(correlation))). Each 1 \(x.unit.isEmpty ? "unit" : x.unit) more \(x.label.lowercased()) goes with \(perUnit) \(y.label.lowercased())."
        }
    }

    /// Per-session averages, oldest first.
    public func trend(metric metricName: String, club clubName: String) -> String {
        switch resolve(metricName, clubName) {
        case .failure(let error): return error.message
        case .success(let (metric, selected, clubLabel)):
            let points = Analysis.bySession(selected, metric)
            guard !points.isEmpty else { return "No \(metric.label.lowercased()) measured for \(clubLabel)." }
            let list = points.suffix(12).map {
                "\($0.date.formatted(.dateTime.month(.abbreviated).day())): \(metric.format($0.mean)) (\($0.count))"
            }.joined(separator: ", ")
            return "\(metric.label) by session, \(clubLabel), oldest first: \(list)."
        }
    }

    /// A chart the model asked for, computed here.
    public func chart(kind: String, metric metricName: String, second: String, club clubName: String) -> DeepDiveChart? {
        guard case .success(let (metric, selected, clubLabel)) = resolve(metricName, clubName), !selected.isEmpty else { return nil }
        switch kind.lowercased() {
        case "scatter":
            guard let x = Self.metric(named: second), x != metric else { return nil }
            let r = Analysis.relationship(selected, x: x, y: metric)
            return r.points.count >= 3 ? .scatter(title: "\(metric.label) vs \(x.label) · \(clubLabel)", relationship: r) : nil
        case "trend":
            let points = Analysis.bySession(selected, metric)
            return points.count >= 2 ? .trend(title: "\(metric.label) by session · \(clubLabel)", metric: metric, points: points) : nil
        default:
            let bins = Analysis.histogram(selected, metric)
            return bins.isEmpty ? nil : .histogram(title: "\(metric.label) · \(clubLabel)", metric: metric, bins: bins)
        }
    }
}

public enum ToolkitError: Error, Equatable {
    case unknownMetric(String)
    case unknownClub(String)

    public var message: String {
        switch self {
        case .unknownMetric(let name): return "Unknown metric \"\(name)\". Use one of: \(ShotToolkit.metricIDs.joined(separator: ", "))."
        case .unknownClub(let name): return "No club called \"\(name)\" in these sessions. Use a club from the list, or \"all\"."
        }
    }
}

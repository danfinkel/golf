import SwiftData
import SwiftUI
import TrackManKit

/// One shot, ready to show: a title, its ball flight, where it hit the face,
/// and the numbers TrackMan measured. Built from a practice shot or a shot on
/// a course hole, so both open the same screen.
struct ShotSnapshot: Identifiable {
    let id: String
    let club: String?
    let title: String
    let subtitle: String
    let flight: BallFlightInput
    let strike: FaceStrike?
    /// Club path, face angle, face to path and attack angle. Always four
    /// entries, with "–" where TrackMan has no value.
    let clubStats: [Stat]
    let stats: [Stat]

    /// The club numbers, read for a right-hander.
    static let clubMetrics: [ShotMetric] = [.clubPath, .faceAngle, .faceToPath, .attackAngle]

    struct Stat: Identifiable {
        let label: String
        let value: String
        var id: String { label }
    }

    var path: BallFlightPath? { BallFlight.path(for: flight) }
    var faceKind: ClubFaceKind { ClubFaceKind(club: club) }

    init(shot: StoredShot, number: Int? = nil) {
        id = shot.id
        club = shot.club
        title = ClubMetrics.label(shot.club)
        let when = shot.date.formatted(.dateTime.month().day().hour().minute())
        subtitle = number.map { "Shot \($0) · \(when)" } ?? when
        let record = shot.record
        flight = BallFlightInput(record: record)
        strike = FaceStrike(impactOffset: shot.impactOffset, impactHeight: shot.impactHeight)
        clubStats = Self.clubMetrics.map { metric in
            Stat(label: metric.label, value: record.value(metric).map { Self.format(metric, $0) } ?? "–")
        }
        let shown: [ShotMetric] = [.carry, .total, .ballSpeed, .clubSpeed, .smashFactor, .launchAngle,
                                   .spinRate, .spinAxis, .maxHeight, .carrySide, .dynamicLoft, .curve]
        stats = shown.compactMap { (metric: ShotMetric) -> Stat? in
            guard let value = record.value(metric) else { return nil }
            return Stat(label: metric.label, value: Self.format(metric, value))
        }
    }

    init(holeShot shot: Scorecard.HoleShot, number: Int, hole: Int?) {
        id = "hole\(hole ?? 0)#\(number)"
        club = shot.club
        title = shot.club.map(ClubMetrics.label) ?? "Shot \(number)"
        subtitle = hole.map { "Hole \($0) · Shot \(number)" } ?? "Shot \(number)"
        let m = shot.measurement
        flight = BallFlightInput(ballSpeed: m?.ballSpeed, launchAngle: m?.launchAngle, launchDirection: m?.launchDirection,
                                 spinRate: m?.spinRate, spinAxis: m?.spinAxis, carry: m?.carry, carrySide: m?.carrySide,
                                 curve: m?.curve, maxHeight: m?.maxHeight, total: m?.total ?? shot.total)
        strike = shot.strike
        // Club numbers come with the round when TrackMan serves them.
        var club: [ShotMetric: Double] = [:]
        club[.clubPath] = m?.clubPath
        club[.faceAngle] = m?.faceAngle
        club[.faceToPath] = m?.faceToPath
        club[.attackAngle] = m?.attackAngle
        clubStats = Self.clubMetrics.map { metric in
            Stat(label: metric.label, value: club[metric].map { Self.format(metric, metric.display($0)) } ?? "–")
        }
        let pairs: [(ShotMetric, Double?)] = [
            (.carry, m?.carry), (.total, m?.total ?? shot.total), (.ballSpeed, m?.ballSpeed), (.clubSpeed, m?.clubSpeed),
            (.smashFactor, m?.smashFactor), (.launchAngle, m?.launchAngle), (.spinRate, m?.spinRate), (.spinAxis, m?.spinAxis),
            (.maxHeight, m?.maxHeight), (.carrySide, m?.carrySide), (.dynamicLoft, m?.dynamicLoft), (.curve, m?.curve),
        ]
        stats = pairs.compactMap { (pair: (ShotMetric, Double?)) -> Stat? in
            let metric = pair.0
            guard let raw = pair.1 else { return nil }
            return Stat(label: metric.label, value: Self.format(metric, metric.display(raw)))
        }
    }

    /// Sides read as left/right instead of a sign.
    private static func format(_ metric: ShotMetric, _ value: Double) -> String {
        switch metric {
        case .carrySide, .totalSide, .curve:
            let yards = Format.whole(abs(value)) ?? 0
            return yards == 0 ? "On line" : "\(yards) yd \(value > 0 ? "R" : "L")"
        case .clubPath:
            return angle(value, positive: "in-to-out", negative: "out-to-in")
        case .faceAngle:
            return angle(value, positive: "open", negative: "closed")
        case .faceToPath:
            return angle(value, positive: "open", negative: "closed")
        case .attackAngle:
            return angle(value, positive: "up", negative: "down")
        default:
            return metric.format(value)
        }
    }
}

extension ShotSnapshot {
    /// "2.1° in-to-out"; zero reads as "0.0° square".
    fileprivate static func angle(_ value: Double, positive: String, negative: String) -> String {
        let magnitude = abs(value).formatted(.number.precision(.fractionLength(1)))
        if magnitude == "0.0" { return "0.0° square" }
        return "\(magnitude)° \(value > 0 ? positive : negative)"
    }

    var hasClubData: Bool { clubStats.contains { $0.value != "–" } }
}

/// A shot's own page: the flight replayed, the strike on the face, and the numbers.
struct ShotDetailView: View {
    let snapshot: ShotSnapshot
    /// Other strikes to show faintly on the face, for context (same club, same session).
    var otherStrikes: [FaceStrike] = []
    /// What "Copy as an AI prompt" copies.
    let prompt: PromptSubject

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text(snapshot.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let path = snapshot.path {
                    BallFlightCard(path: path)
                } else {
                    DashboardCard(title: "Ball flight", subtitle: "TrackMan didn't measure enough of this shot to fly it.", headline: nil, showsChevron: false) {
                        EmptyView()
                    }
                }
                DashboardCard(title: "Club at impact",
                              subtitle: snapshot.hasClubData ? "Path and face, for a right-hander" : "TrackMan didn't measure club data on this shot",
                              headline: nil, showsChevron: false) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], alignment: .leading, spacing: 12) {
                        ForEach(snapshot.clubStats) { stat in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(stat.label)
                                    .font(.caption.weight(.semibold)).textCase(.uppercase).tracking(0.6)
                                    .foregroundStyle(.secondary)
                                Text(stat.value)
                                    .font(Theme.score(.title3)).foregroundStyle(Theme.pine)
                                    .lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                if let strike = snapshot.strike {
                    ClubFaceCard(kind: snapshot.faceKind, strike: strike, others: otherStrikes)
                }
                CopyPromptButton(subject: prompt)
                if !snapshot.stats.isEmpty {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(snapshot.stats) { stat in
                            StatTile(label: stat.label, value: stat.value)
                        }
                    }
                }
            }
            .padding()
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle(snapshot.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Ball flight

/// Which way the flight is drawn.
enum FlightCamera: String, CaseIterable, Identifiable {
    case behind = "Behind"
    case side = "Side"
    case above = "Above"
    var id: String { rawValue }
}

/// The shot replayed: the ball traces its flight and rolls out, then the
/// carry, total and apex are labeled. Tap Replay to fly it again.
struct BallFlightCard: View {
    let path: BallFlightPath
    @State private var camera: FlightCamera = .behind
    @State private var startedAt = Date()
    @State private var finished = false

    /// Faster than real time, so a drive isn't a ten-second wait.
    private static let speed = 1.6

    var body: some View {
        DashboardCard(title: "Ball flight", subtitle: subtitle, headline: nil, showsChevron: false) {
            Picker("View", selection: $camera) {
                ForEach(FlightCamera.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            TimelineView(.animation(minimumInterval: nil, paused: finished)) { timeline in
                let elapsed = finished ? path.duration : timeline.date.timeIntervalSince(startedAt) * Self.speed
                BallFlightCanvas(path: path, camera: camera, time: min(elapsed, path.duration),
                                 showLabels: elapsed >= path.duration)
                    .onChange(of: elapsed >= path.duration) { _, done in
                        if done { finished = true }
                    }
            }
            .frame(height: 260)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .accessibilityLabel(accessibilitySummary)

            HStack {
                Text(legend).font(.footnote).foregroundStyle(.secondary)
                Spacer()
                Button {
                    startedAt = Date()
                    finished = false
                } label: {
                    Label("Replay", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .onAppear {
            startedAt = Date()
            finished = false
        }
    }

    private var subtitle: String {
        "\(yards(path.landing.x)) carry · \(yards(path.apex.z)) high · \(String(format: "%.1f", path.landing.time)) s hang time"
    }

    private var legend: String {
        let side = Units.yards(fromMeters: path.finish.y)
        let sideText = abs(side) < 0.5 ? "on line" : "\(Format.whole(abs(side)) ?? 0) yd \(side > 0 ? "right" : "left")"
        return "Finished \(yards(path.finish.x)) out, \(sideText)"
    }

    private var accessibilitySummary: String {
        "Ball flight. Carry \(yards(path.landing.x)), total \(yards(path.finish.x)), apex \(yards(path.apex.z))."
    }

    private func yards(_ meters: Double) -> String {
        "\(Format.whole(Units.yards(fromMeters: meters)) ?? 0) yd"
    }
}

/// Draws the path at one moment, from one camera.
struct BallFlightCanvas: View {
    let path: BallFlightPath
    let camera: FlightCamera
    let time: Double
    let showLabels: Bool

    private static let sky = [Color(red: 0.55, green: 0.75, blue: 0.93), Color(red: 0.85, green: 0.92, blue: 0.97)]
    private static let grass = [Color(red: 0.36, green: 0.62, blue: 0.30), Color(red: 0.20, green: 0.45, blue: 0.20)]
    private static let fairwayStripe = Color(red: 0.45, green: 0.72, blue: 0.36)

    var body: some View {
        Canvas { context, size in
            let projection = Projection(path: path, camera: camera, size: size)
            drawScene(&context, size: size, projection: projection)

            // The whole flight, faintly, then the part flown so far.
            let ghost = line(path.points, projection)
            context.stroke(ghost, with: .color(.white.opacity(0.28)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
            let trail = path.trail(until: time)
            context.stroke(line(trail, projection), with: .color(Theme.flag),
                           style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))

            // Shadow on the ground, then the ball.
            let ball = path.position(at: time)
            if camera == .behind {
                let shadow = projection.point(FlightPoint(time: ball.time, x: ball.x, y: ball.y, z: 0))
                context.fill(Path(ellipseIn: CGRect(x: shadow.x - 4, y: shadow.y - 1.5, width: 8, height: 3)),
                             with: .color(.black.opacity(0.25)))
            }
            let at = projection.point(ball)
            let radius = projection.ballRadius(ball)
            context.fill(Path(ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)),
                         with: .color(.white))
            context.stroke(Path(ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)),
                           with: .color(.black.opacity(0.35)), lineWidth: 0.75)

            if showLabels { drawLabels(&context, projection: projection) }
        }
    }

    private func line(_ points: [FlightPoint], _ projection: Projection) -> Path {
        Path { p in
            for (index, point) in points.enumerated() {
                let screen = projection.point(point)
                if index == 0 { p.move(to: screen) } else { p.addLine(to: screen) }
            }
        }
    }

    private func drawScene(_ context: inout GraphicsContext, size: CGSize, projection: Projection) {
        let full = CGRect(origin: .zero, size: size)
        switch camera {
        case .behind, .side:
            let horizon = projection.horizonY
            context.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: horizon)),
                         with: .linearGradient(Gradient(colors: Self.sky), startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))
            context.fill(Path(CGRect(x: 0, y: horizon, width: size.width, height: size.height - horizon)),
                         with: .linearGradient(Gradient(colors: Self.grass), startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: size.height)))
        case .above:
            context.fill(Path(full), with: .linearGradient(Gradient(colors: Array(Self.grass.reversed())),
                                                            startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        }

        let far = projection.farthest
        // A generic fairway down the target line.
        if camera != .side {
            let halfWidth = projection.fairwayHalfWidth
            let corners = [FlightPoint(time: 0, x: 0, y: -halfWidth * 0.6, z: 0),
                           FlightPoint(time: 0, x: far, y: -halfWidth, z: 0),
                           FlightPoint(time: 0, x: far, y: halfWidth, z: 0),
                           FlightPoint(time: 0, x: 0, y: halfWidth * 0.6, z: 0)]
            context.fill(Path { p in
                p.addLines(corners.map(projection.point))
                p.closeSubpath()
            }, with: .color(Self.fairwayStripe.opacity(0.55)))
            context.stroke(line([FlightPoint(time: 0, x: 0, y: 0, z: 0), FlightPoint(time: 0, x: far, y: 0, z: 0)], projection),
                           with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
        }

        // Yardage markers every 50 yards (25 for short shots).
        let stepYards = Units.yards(fromMeters: far) > 140 ? 50.0 : 25.0
        var yardage = stepYards
        var lastLabelY = CGFloat.infinity
        markers: while yardage / Units.yardsPerMeter < far {
            let x = yardage / Units.yardsPerMeter
            let label = Text("\(Int(yardage))").font(.caption2.weight(.semibold)).foregroundColor(.white.opacity(0.85))
            yardage += stepYards
            switch camera {
            case .behind, .above:
                let edge = projection.fairwayHalfWidth * 1.25
                let a = projection.point(FlightPoint(time: 0, x: x, y: -edge, z: 0))
                let b = projection.point(FlightPoint(time: 0, x: x, y: edge, z: 0))
                // Far markers crowd the horizon from behind; stop when they would overlap.
                guard lastLabelY - b.y >= 12 else { break markers }
                lastLabelY = b.y
                context.stroke(Path { $0.move(to: a); $0.addLine(to: b) }, with: .color(.white.opacity(0.35)), lineWidth: 1)
                context.draw(label, at: CGPoint(x: b.x + 4, y: b.y), anchor: .leading)
            case .side:
                let p = projection.point(FlightPoint(time: 0, x: x, y: 0, z: 0))
                context.stroke(Path { $0.move(to: p); $0.addLine(to: CGPoint(x: p.x, y: p.y + 5)) }, with: .color(.white.opacity(0.6)), lineWidth: 1)
                context.draw(label, at: CGPoint(x: p.x, y: p.y + 7), anchor: .top)
            }
        }
    }

    private func drawLabels(_ context: inout GraphicsContext, projection: Projection) {
        func yards(_ meters: Double) -> String { "\(Format.whole(Units.yards(fromMeters: meters)) ?? 0)" }
        func tag(_ text: String, at point: CGPoint, anchor: UnitPoint) {
            // Fixed dark text on a white chip: Theme.ink turns light in dark mode.
            let label = Text(text).font(.caption.weight(.bold)).foregroundColor(Color(white: 0.12))
            let resolved = context.resolve(label)
            let size = resolved.measure(in: CGSize(width: 200, height: 40))
            let origin = CGPoint(x: point.x - size.width * anchor.x - 5, y: point.y - size.height * anchor.y - 2)
            let box = CGRect(origin: origin, size: CGSize(width: size.width + 10, height: size.height + 4))
            context.fill(Path(roundedRect: box, cornerRadius: 5), with: .color(.white.opacity(0.9)))
            context.draw(resolved, at: CGPoint(x: box.midX, y: box.midY), anchor: .center)
        }

        let landing = projection.point(path.landing)
        context.fill(Path(ellipseIn: CGRect(x: landing.x - 3, y: landing.y - 3, width: 6, height: 6)), with: .color(Theme.flag))
        tag("Carry \(yards(path.landing.x))", at: CGPoint(x: landing.x, y: landing.y - 8), anchor: .bottom)

        if path.hasRoll {
            let finish = projection.point(path.finish)
            tag("Total \(yards(path.finish.x))", at: CGPoint(x: finish.x, y: finish.y + 8), anchor: .top)
        }
        if camera != .above {
            let apex = projection.point(path.apex)
            tag("Apex \(yards(path.apex.z))", at: CGPoint(x: apex.x, y: apex.y - 8), anchor: .bottom)
        }
    }
}

/// Maps a point in meters to the canvas for one camera, framed so the
/// whole shot fits.
private struct Projection {
    let camera: FlightCamera
    let size: CGSize
    /// Downrange meters the scene covers.
    let farthest: Double
    let horizonY: CGFloat

    /// Half the width of the drawn fairway, meters.
    let fairwayHalfWidth: Double

    // Behind: a camera raised a little behind the tee, like a tracer shot on TV.
    private var back = 0.0
    private var eye = 1.5
    private var focal = 1.0

    // Side and above: a flat scale.
    private var scale = 1.0
    private var originX: CGFloat = 0
    private var originY: CGFloat = 0

    init(path: BallFlightPath, camera: FlightCamera, size: CGSize) {
        self.camera = camera
        self.size = size
        let reach = max(path.points.map(\.x).max() ?? 1, 10)
        farthest = reach * 1.12
        fairwayHalfWidth = min(22, max(10, reach * 0.08))
        let w = Double(size.width), h = Double(size.height)

        switch camera {
        case .behind:
            // Locals first: closures can't read self before init finishes.
            let cameraBack = max(8, reach * 0.15)
            let cameraEye = max(1.5, reach * 0.07)
            let apex = path.apex
            // Tee at 90% down the canvas, apex at 12%: solve for focal length and horizon.
            let teeTerm = cameraEye / cameraBack
            let apexTerm = max(apex.z - cameraEye, 1) / (apex.x + cameraBack)
            var f = 0.78 * h / (teeTerm + apexTerm)
            // Keep the widest point of the shot inside the frame.
            let widest = path.points.map { abs($0.y) / ($0.x + cameraBack) }.max() ?? 0
            if widest > 0 { f = min(f, 0.44 * w / widest) }
            back = cameraBack
            eye = cameraEye
            focal = f
            horizonY = CGFloat(0.9 * h - f * teeTerm)
        case .side:
            let top = max(path.apex.z, 5)
            scale = min((w - 24) / farthest, (h * 0.68) / top)
            originX = 12
            originY = CGFloat(h * 0.82)
            horizonY = originY
        case .above:
            let (left, right) = path.lateralExtent
            let wide = max(-left, right, 15) * 2.4
            scale = min((h - 24) / farthest, w / wide)
            originX = CGFloat(w / 2)
            originY = CGFloat(h - 12)
            horizonY = 0
        }
    }

    func point(_ p: FlightPoint) -> CGPoint {
        switch camera {
        case .behind:
            let depth = max(p.x + back, 0.5)
            return CGPoint(x: Double(size.width) / 2 + focal * p.y / depth,
                           y: Double(horizonY) + focal * (eye - p.z) / depth)
        case .side:
            return CGPoint(x: originX + CGFloat(p.x * scale), y: originY - CGFloat(p.z * scale))
        case .above:
            return CGPoint(x: originX + CGFloat(p.y * scale), y: originY - CGFloat(p.x * scale))
        }
    }

    /// The ball shrinks into the distance when seen from behind.
    func ballRadius(_ p: FlightPoint) -> CGFloat {
        guard camera == .behind else { return 4 }
        return CGFloat(min(7, max(2.5, focal * 0.12 / (p.x + back))))
    }
}

// MARK: - Club face

/// The strike drawn on a club face, with what it means.
struct ClubFaceCard: View {
    let kind: ClubFaceKind
    let strike: FaceStrike
    var others: [FaceStrike] = []

    var body: some View {
        DashboardCard(title: "Strike", subtitle: strike.summary, headline: nil, showsChevron: false) {
            ClubFaceView(kind: kind, strikes: others, highlight: strike)
                .frame(height: 190)
            if let effect = strike.effect(on: kind) {
                Text(effect).font(.footnote).foregroundStyle(.secondary)
            }
            if !others.isEmpty {
                Text("Faint dots are your other strikes with this club in the same session.")
                    .font(.caption).foregroundStyle(.tertiary)
            }
        }
    }
}

/// A club face, drawn to scale in millimeters, with impact locations on
/// it. Heel on the left and toe on the right, matching the strike map.
struct ClubFaceView: View {
    let kind: ClubFaceKind
    var strikes: [FaceStrike] = []
    var highlight: FaceStrike? = nil
    /// The strikes' average and scatter, drawn as a ring over the dots.
    var spread: FaceStrikeSpread? = nil

    var body: some View {
        Canvas { context, size in
            let face = kind.faceSize
            let all = strikes + (highlight.map { [$0] } ?? [])
            // Leave room for strikes that land off the drawn face.
            let spanX = max(face.width + 36, (all.map { abs($0.toe) }.max() ?? 0) * 2 + 16)
            let spanY = max(face.height + 30, (all.map { abs($0.high) }.max() ?? 0) * 2 + 16)
            let mm = min(Double(size.width) / spanX, Double(size.height - 18) / spanY)
            let center = CGPoint(x: size.width / 2 + 6, y: (size.height - 18) / 2)
            func point(_ toe: Double, _ high: Double) -> CGPoint {
                CGPoint(x: center.x + CGFloat(toe * mm), y: center.y - CGFloat(high * mm))
            }

            let w = face.width, h = face.height
            let outline = facePath(width: w, height: h, point: point)

            // Hosel, on the heel side.
            let hoselBase = point(-w / 2 + 4, h * 0.2)
            let hoselTop = point(-w / 2 - 10, h * 0.2 + 16)
            if kind != .putter {
                context.stroke(Path { $0.move(to: hoselBase); $0.addLine(to: hoselTop) },
                               with: .color(Color(white: 0.45)), style: StrokeStyle(lineWidth: CGFloat(9 * mm), lineCap: .round))
            } else {
                let shaftBase = point(-w / 2 + 12, h / 2)
                context.stroke(Path { $0.move(to: shaftBase); $0.addLine(to: point(-w / 2 + 6, h / 2 + 20)) },
                               with: .color(Color(white: 0.45)), style: StrokeStyle(lineWidth: CGFloat(5 * mm), lineCap: .round))
            }

            context.fill(outline, with: .linearGradient(
                Gradient(colors: [Color(white: 0.78), Color(white: 0.55)]),
                startPoint: point(0, h / 2), endPoint: point(0, -h / 2)))
            context.stroke(outline, with: .color(Color(white: 0.35)), lineWidth: 1.5)

            // Score lines across the middle of the face.
            var context2 = context
            context2.clip(to: outline)
            let grooves = kind == .driver || kind == .wood || kind == .hybrid ? 4 : (kind == .putter ? 0 : 10)
            if grooves > 0 {
                let spacing = (h * 0.7) / Double(grooves)
                for i in 0..<grooves {
                    let y = -h * 0.35 + spacing * (Double(i) + 0.5)
                    context2.stroke(Path { $0.move(to: point(-w * 0.32, y)); $0.addLine(to: point(w * 0.32, y)) },
                                    with: .color(Color(white: 0.4).opacity(0.45)), lineWidth: 1)
                }
            }

            // The sweet spot: center cross and the "centered" ring.
            let ring = FaceStrike.centeredWithin * mm
            context2.stroke(Path(ellipseIn: CGRect(x: center.x - ring, y: center.y - ring, width: ring * 2, height: ring * 2)),
                            with: .color(Theme.pine.opacity(0.8)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            context2.stroke(Path { p in
                p.move(to: point(-3, 0)); p.addLine(to: point(3, 0))
                p.move(to: point(0, -3)); p.addLine(to: point(0, 3))
            }, with: .color(Color(white: 0.25)), lineWidth: 1)

            // Strikes: the others faint, the highlighted one bold on top.
            for strike in strikes {
                let p = point(strike.toe, strike.high)
                context.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)),
                             with: .color((strike.isCentered ? Theme.pine : Theme.flag).opacity(highlight == nil ? 0.85 : 0.4)))
            }
            if let spread {
                // About two thirds of strikes fall inside this ring, which
                // sits on the average strike.
                let c = point(spread.average.toe, spread.average.high)
                let rx = CGFloat(max(spread.spreadToe, 1.5) * mm), ry = CGFloat(max(spread.spreadHigh, 1.5) * mm)
                let ring = Path(ellipseIn: CGRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2))
                context.fill(ring, with: .color(Theme.ink.opacity(0.12)))
                context.stroke(ring, with: .color(Theme.ink.opacity(0.75)), lineWidth: 1.5)
                // The average strike: a diamond.
                let d: CGFloat = 6
                let diamond = Path { p in
                    p.move(to: CGPoint(x: c.x, y: c.y - d)); p.addLine(to: CGPoint(x: c.x + d, y: c.y))
                    p.addLine(to: CGPoint(x: c.x, y: c.y + d)); p.addLine(to: CGPoint(x: c.x - d, y: c.y))
                    p.closeSubpath()
                }
                context.fill(diamond, with: .color(Theme.ink))
                context.stroke(diamond, with: .color(.white), lineWidth: 1.5)
            }
            if let highlight {
                let p = point(highlight.toe, highlight.high)
                // A ball-sized mark: 42.7 mm across.
                let r = CGFloat(21.35 * mm)
                context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                             with: .color(.white.opacity(0.25)))
                context.stroke(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                               with: .color(.white.opacity(0.7)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                context.fill(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)), with: .color(Theme.flag))
                context.stroke(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)), with: .color(.white), lineWidth: 2)
            }

            let labelY = size.height - 8
            context.draw(Text("Heel").font(.caption2.weight(.semibold)).foregroundColor(.secondary),
                         at: CGPoint(x: point(-w / 2, 0).x, y: labelY), anchor: .leading)
            context.draw(Text("Toe").font(.caption2.weight(.semibold)).foregroundColor(.secondary),
                         at: CGPoint(x: point(w / 2, 0).x, y: labelY), anchor: .trailing)
        }
        .accessibilityElement()
        .accessibilityLabel(highlight.map { "Strike: \($0.summary)" } ?? spread.map { "Strike spread: \($0.summary)" } ?? "Strike map, \(strikes.count) strikes")
    }

    /// The face outline for the club kind, centered on (0, 0) in mm.
    private func facePath(width w: Double, height h: Double, point: (Double, Double) -> CGPoint) -> Path {
        switch kind {
        case .driver, .wood, .hybrid:
            // Rounded, a little taller at the toe.
            return Path { p in
                p.move(to: point(-w / 2 + 8, -h / 2))
                p.addLine(to: point(w / 2 - 14, -h / 2))
                p.addQuadCurve(to: point(w / 2, -h / 2 + 18), control: point(w / 2, -h / 2))
                p.addCurve(to: point(w / 2 - 22, h / 2 + 2), control1: point(w / 2 + 2, h / 2 - 6), control2: point(w / 2 - 6, h / 2 + 2))
                p.addCurve(to: point(-w / 2 + 6, h / 2 - 12), control1: point(-w / 6, h / 2 + 2), control2: point(-w / 2 + 14, h / 2 - 6))
                p.addQuadCurve(to: point(-w / 2 + 8, -h / 2), control: point(-w / 2 - 4, -h / 2 + 6))
                p.closeSubpath()
            }
        case .iron, .wedge:
            // Straight leading edge, low heel, high rounded toe.
            let heelTop = h / 2 - h * 0.28
            return Path { p in
                p.move(to: point(-w / 2, -h / 2))
                p.addLine(to: point(w / 2 - 10, -h / 2))
                p.addQuadCurve(to: point(w / 2, -h / 2 + 12), control: point(w / 2, -h / 2))
                p.addQuadCurve(to: point(w / 2 - 16, h / 2), control: point(w / 2 + 2, h / 2))
                p.addLine(to: point(-w / 2 + 4, heelTop))
                p.addQuadCurve(to: point(-w / 2, heelTop - 6), control: point(-w / 2, heelTop))
                p.closeSubpath()
            }
        case .putter:
            return Path(roundedRect: CGRect(origin: point(-w / 2, h / 2),
                                            size: CGSize(width: point(w / 2, 0).x - point(-w / 2, 0).x,
                                                         height: point(0, -h / 2).y - point(0, h / 2).y)),
                        cornerRadius: 4)
        }
    }
}

// MARK: - Strike spread

/// Every strike of a session or round on one face: how many were centered,
/// where they land on average and how widely they scatter. A club picker
/// narrows it to one club, drawn on that club's face.
struct StrikeSpreadCard: View {
    /// Club name and strike, one per shot that has a strike location.
    let strikes: [(club: String, strike: FaceStrike)]
    var subtitle = "Where the ball met the face"
    @State private var club: String? = nil

    /// Clubs by how many strikes they have, most first.
    private var clubs: [String] {
        let counts = Dictionary(grouping: strikes, by: { $0.club }).mapValues { $0.count }
        return counts.keys.sorted { (counts[$0] ?? 0, $1) > (counts[$1] ?? 0, $0) }
    }

    private var shown: [FaceStrike] {
        strikes.filter { club == nil || $0.club == club }.map { $0.strike }
    }

    /// One club draws its own face; all clubs draw the most-used club's.
    private var kind: ClubFaceKind { ClubFaceKind(club: club ?? clubs.first) }

    var body: some View {
        if let spread = FaceStrikeSpread(shown) {
            DashboardCard(title: "Strike spread", subtitle: subtitle, headline: spread.headline, showsChevron: false) {
                if clubs.count > 1 {
                    Picker("Club", selection: $club) {
                        Text("All clubs").tag(String?.none)
                        ForEach(clubs, id: \.self) { Text(ClubMetrics.label($0)).tag(String?.some($0)) }
                    }
                    .pickerStyle(.menu)
                    .tint(Theme.pine)
                }
                HStack(spacing: 8) {
                    ClubFaceView(kind: kind, strikes: shown, spread: spread)
                        .frame(maxWidth: .infinity)
                    StrikeBullseyeView(strikes: shown, spread: spread)
                        .frame(width: 150)
                }
                .frame(height: 170)
                HStack(spacing: 12) {
                    StatTile(label: "Pattern", value: spread.grade, detail: "Avg \(Int(spread.averageMiss.rounded())) mm from center")
                    StatTile(label: "Average strike", value: spread.average.isCentered ? "Center" : shortOffset(spread.average),
                             detail: "\(spread.count) \(spread.count == 1 ? "shot" : "shots")")
                }
                Text(spread.summary).font(.footnote).foregroundStyle(.secondary)
                Text("Green dots were centered, red were not. The diamond is your average strike. The bullseye puts every strike on rings 5 mm apart around the sweet spot; the dark circle is 1 sigma, where about two thirds land." +
                     (club == nil && clubs.count > 1 ? " All clubs are drawn on a \(ClubMetrics.label(clubs.first ?? "")) face." : ""))
                    .font(.caption).foregroundStyle(.tertiary)
            }
        }
    }

    /// "4 toe, 2 low", in mm.
    private func shortOffset(_ strike: FaceStrike) -> String {
        var parts: [String] = []
        let across = Int(abs(strike.toe).rounded()), upDown = Int(abs(strike.high).rounded())
        if across >= 1 { parts.append("\(across) \(strike.toe > 0 ? "toe" : "heel")") }
        if upDown >= 1 { parts.append("\(upDown) \(strike.high > 0 ? "high" : "low")") }
        return parts.isEmpty ? "Center" : parts.joined(separator: ", ")
    }
}

/// The same strikes as the club face, on a target centered on the sweet
/// spot: rings every 5 mm (10 mm for wide patterns), the green bull is the
/// "centered" zone, and a 1-sigma circle sits on the average strike. Heel
/// is on the left and toe on the right, matching the face.
struct StrikeBullseyeView: View {
    let strikes: [FaceStrike]
    let spread: FaceStrikeSpread

    /// The outer ring's radius in mm: at least 20, and wide enough for the
    /// strikes and the sigma circle, up to 40. Strikes past it sit on the rim.
    private var outerRing: Double {
        let far = strikes.map { ($0.toe * $0.toe + $0.high * $0.high).squareRoot() }.max() ?? 0
        let avg = (spread.average.toe * spread.average.toe + spread.average.high * spread.average.high).squareRoot()
        let needed = max(far, avg + spread.sigmaRadius) + 2
        return min(40, max(20, (needed / 5).rounded(.up) * 5))
    }

    var body: some View {
        let outer = outerRing
        let step = outer > 25 ? 10.0 : 5.0
        Canvas { context, size in
            let radius = min(size.width, size.height - 18) / 2 - 2
            let center = CGPoint(x: size.width / 2, y: (size.height - 18) / 2)
            let px = Double(radius) / outer
            func point(_ toe: Double, _ high: Double) -> CGPoint {
                // Clamp anything past the outer ring onto it.
                let d = (toe * toe + high * high).squareRoot()
                let k = d > outer ? outer / d : 1
                return CGPoint(x: center.x + CGFloat(toe * k * px), y: center.y - CGFloat(high * k * px))
            }
            func circle(_ c: CGPoint, _ r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            }

            // Rings, outside in, alternating shades; the bull is green.
            var ringRadii: [Double] = []
            var r = outer
            while r > FaceStrike.centeredWithin + 0.01 { ringRadii.append(r); r -= step }
            for (i, mm) in ringRadii.enumerated() {
                context.fill(circle(center, CGFloat(mm * px)),
                             with: .color(Color(white: i.isMultiple(of: 2) ? 0.9 : 0.8)))
                context.stroke(circle(center, CGFloat(mm * px)), with: .color(Color(white: 0.6)), lineWidth: 0.75)
            }
            let bull = circle(center, CGFloat(FaceStrike.centeredWithin * px))
            context.fill(bull, with: .color(Theme.pine.opacity(0.35)))
            context.stroke(bull, with: .color(Theme.pine.opacity(0.8)), lineWidth: 1)
            context.stroke(Path { p in
                p.move(to: CGPoint(x: center.x - radius, y: center.y)); p.addLine(to: CGPoint(x: center.x + radius, y: center.y))
                p.move(to: CGPoint(x: center.x, y: center.y - radius)); p.addLine(to: CGPoint(x: center.x, y: center.y + radius))
            }, with: .color(Color(white: 0.45).opacity(0.5)), lineWidth: 0.5)

            for strike in strikes {
                let p = point(strike.toe, strike.high)
                context.fill(circle(p, 3.5), with: .color((strike.isCentered ? Theme.pine : Theme.flag).opacity(0.85)))
            }

            // The 1-sigma circle on the average strike, and the average as a diamond.
            let c = point(spread.average.toe, spread.average.high)
            if spread.count > 1 {
                let sigma = circle(c, CGFloat(max(spread.sigmaRadius, 1) * px))
                context.fill(sigma, with: .color(Theme.ink.opacity(0.12)))
                context.stroke(sigma, with: .color(Theme.ink.opacity(0.8)), lineWidth: 1.5)
            }
            let d: CGFloat = 5
            let diamond = Path { p in
                p.move(to: CGPoint(x: c.x, y: c.y - d)); p.addLine(to: CGPoint(x: c.x + d, y: c.y))
                p.addLine(to: CGPoint(x: c.x, y: c.y + d)); p.addLine(to: CGPoint(x: c.x - d, y: c.y))
                p.closeSubpath()
            }
            context.fill(diamond, with: .color(Theme.ink))
            context.stroke(diamond, with: .color(.white), lineWidth: 1.5)

            let labelY = size.height - 8
            context.draw(Text("Heel").font(.caption2.weight(.semibold)).foregroundColor(.secondary),
                         at: CGPoint(x: center.x - radius, y: labelY), anchor: .leading)
            context.draw(Text("\(Int(outer)) mm").font(.caption2).foregroundColor(.secondary),
                         at: CGPoint(x: center.x, y: labelY), anchor: .center)
            context.draw(Text("Toe").font(.caption2.weight(.semibold)).foregroundColor(.secondary),
                         at: CGPoint(x: center.x + radius, y: labelY), anchor: .trailing)
        }
        .accessibilityElement()
        .accessibilityLabel("Strike bullseye: \(spread.centered) of \(spread.count) in the center ring; 1 sigma is \(Int(spread.sigmaRadius.rounded())) mm around the average strike")
    }
}

// MARK: - Session shot list

/// Every shot in one practice session, in the order hit. Tap one to replay it.
struct SessionShotsView: View {
    let session: StoredActivity
    @Environment(\.modelContext) private var context
    @Query private var shots: [StoredShot]
    /// Routine runs graded from this session.
    @Query private var runs: [StoredRoutineRun]
    @State private var pickingRoutine = false
    @State private var openedRun: StoredRoutineRun?

    init(session: StoredActivity) {
        self.session = session
        let id = session.id
        _shots = Query(filter: #Predicate<StoredShot> { $0.activityID == id }, sort: \StoredShot.date)
        _runs = Query(filter: #Predicate<StoredRoutineRun> { $0.activityID == id }, sort: \StoredRoutineRun.createdAt)
    }

    private var ordered: [StoredShot] { shots.inHitOrder }

    var body: some View {
        List {
            if shots.isEmpty {
                Text("No shots synced for this session yet. Pull down to refresh.").foregroundStyle(.secondary)
            }
            if !shots.isEmpty, session.simulatorTheme != nil {
                SimulatorThemeSection(session: session)
            }
            if !shots.isEmpty {
                let strikes = shots.compactMap { shot in
                    FaceStrike(impactOffset: shot.impactOffset, impactHeight: shot.impactHeight).map { (club: shot.club, strike: $0) }
                }
                Section {
                    if strikes.isEmpty {
                        Text("TrackMan didn't record where the ball met the face in this session.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        StrikeSpreadCard(strikes: strikes, subtitle: "Every shot this session")
                    }
                }
                .listRowInsets(strikes.isEmpty ? nil : EdgeInsets())
                .listRowBackground(strikes.isEmpty ? nil : Color.clear)
                Section("Routine grade") {
                    ForEach(runs) { run in
                        NavigationLink {
                            RunResultView(run: run)
                        } label: {
                            HStack {
                                Text(run.routineName)
                                Spacer()
                                Text(Format.percent(run.score) ?? "–").monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button {
                        pickingRoutine = true
                    } label: {
                        Label(runs.isEmpty ? "Grade against a routine" : "Grade against another routine",
                              systemImage: "checklist.checked")
                    }
                }
                Section {
                    AskCoachButton(subject: .session(session))
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            Section {
                ForEach(Array(ordered.enumerated()), id: \.element.id) { position, shot in
                    NavigationLink {
                        // Built when opened, not for every row up front.
                        SessionShotPage(shot: shot, number: position + 1, session: shots)
                    } label: {
                        SessionShotRow(number: position + 1, shot: shot)
                    }
                    .accessibilityIdentifier("session-shot-\(position + 1)")
                }
            } footer: {
                if !shots.isEmpty { Text("Carry, ball speed and side. Tap a shot to replay its flight.") }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.ground.ignoresSafeArea())
        .refreshesFromTrackMan()
        .sheet(isPresented: $pickingRoutine) {
            RoutinePickerView { routine in
                let run = StoredRoutineRun(routine: routine, activity: session)
                context.insert(run)
                try? context.save()
                openedRun = run
            }
            .themed()
        }
        .navigationDestination(item: $openedRun) { run in
            RunResultView(run: run)
        }
        .navigationTitle(session.label)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                StarButton(itemID: session.id)
            }
            if !shots.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareToFeedButton(subject: .session(session, shots: shots.map(\.sample)))
                }
            }
        }
    }
}

/// One session shot's page, worked out when it opens.
struct SessionShotPage: View {
    let shot: StoredShot
    let number: Int
    /// Every shot of the session, for the faint strikes on the face.
    let session: [StoredShot]

    var body: some View {
        let others = session.filter { $0.club == shot.club && $0.id != shot.id }.compactMap {
            FaceStrike(impactOffset: $0.impactOffset, impactHeight: $0.impactHeight)
        }
        ShotDetailView(snapshot: ShotSnapshot(shot: shot, number: number), otherStrikes: others,
                       prompt: .practiceShot(shot))
    }
}

/// A practice session opened by id from the day page: looks the session up,
/// so the link carries only a value.
struct PracticeSessionPage: View {
    @Query private var matches: [StoredActivity]

    init(activityID: String) {
        _matches = Query(filter: #Predicate<StoredActivity> { $0.id == activityID })
    }

    var body: some View {
        if let session = matches.first {
            SessionShotsView(session: session)
        } else {
            ContentUnavailableView("Session not found", systemImage: "questionmark.circle",
                                   description: Text("Go back, pull down to refresh, and try again."))
        }
    }
}

struct SessionShotRow: View {
    let number: Int
    let shot: StoredShot

    var body: some View {
        HStack(spacing: 12) {
            Text("\(number)")
                .font(.footnote.weight(.bold)).monospacedDigit()
                .foregroundStyle(.white)
                .frame(width: 28, height: 24)
                .background(Capsule().fill(Theme.range))
            Text(ClubMetrics.label(shot.club)).foregroundStyle(Theme.ink)
            Spacer()
            Text(Format.yards(shot.carry.map(Units.yards(fromMeters:))) ?? "–")
                .monospacedDigit().frame(width: 60, alignment: .trailing)
            Text(Format.mph(shot.ballSpeed.map { $0 * Units.mphPerMetersPerSecond }) ?? "–")
                .monospacedDigit().foregroundStyle(.secondary).frame(width: 64, alignment: .trailing)
            Text(side).font(.footnote).monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
        }
    }

    private var side: String {
        guard let side = shot.carrySide.map(Units.yards(fromMeters:)) else { return "" }
        let yards = Format.whole(abs(side)) ?? 0
        return yards == 0 ? "–" : "\(yards)\(side > 0 ? "R" : "L")"
    }
}

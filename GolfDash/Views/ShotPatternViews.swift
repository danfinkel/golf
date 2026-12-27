import SwiftData
import SwiftUI
import TrackManKit

/// A hole's map, switching between the shots played there and where the
/// golfer's practice shots would finish.
struct HoleMapSwitcher: View {
    let layout: HoleMapLayout
    var overlay: HoleOverlay?
    var source: String?

    private enum Mode: String, CaseIterable, Identifiable {
        case played = "Your shots"
        case pattern = "Shot pattern"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .played

    var body: some View {
        VStack(spacing: 12) {
            Picker("Show on the map", selection: $mode) {
                ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            switch mode {
            case .played: HoleMapCard(layout: layout, overlay: overlay, source: source)
            case .pattern: ShotPatternSection(layout: layout, overlay: overlay, source: source)
            }
        }
    }
}

/// One club's practice shots laid over the hole: how often they find the
/// fairway or green, how often water or sand, and where to aim.
struct ShotPatternSection: View {
    let layout: HoleMapLayout
    let overlay: HoleOverlay?
    let source: String?

    @Query private var allShots: [StoredShot]
    @State private var plans: [Plan]?
    @State private var spotKind: PatternSpot.Kind = .tee
    @State private var club: String?
    @State private var aim = 0

    /// What one spot on the hole can show. Worked out once, so moving the
    /// aim only has to place one club's shots again.
    private struct Plan {
        struct Option: Identifiable {
            let pattern: ShotPattern
            let best: BestAim?
            var id: String { pattern.id }
        }

        let spot: PatternSpot
        let options: [Option]
        /// Usable practice shots with the club played, when it has too few.
        let playedShortfall: Int?
    }

    private var ground: PatternGround? { overlay.map(PatternGround.init) }

    var body: some View {
        VStack(spacing: 12) {
            if let plans, let plan = plans.first(where: { $0.spot.kind == spotKind }) ?? plans.first {
                if plans.count > 1 {
                    Picker("Shot", selection: Binding(get: { plan.spot.kind }, set: { pick(spot: $0) })) {
                        ForEach(plans, id: \.spot.id) { Text($0.spot.kind == .tee ? "Tee shot" : "Approach").tag($0.spot.kind) }
                    }
                    .pickerStyle(.segmented)
                }
                if let option = plan.options.first(where: { $0.id == club }) ?? defaultOption(plan) {
                    content(plan, option)
                } else {
                    DashboardCard(title: "Not enough shots yet",
                                  subtitle: "A club needs \(ShotPattern.minimumShots) full practice swings before its pattern means much.",
                                  headline: nil, showsChevron: false) { EmptyView() }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            }
        }
        .task(id: allShots.count) { build() }
        .onChange(of: overlay) { build() }
    }

    private func pick(spot: PatternSpot.Kind) {
        spotKind = spot
        club = nil
        aim = 0
    }

    private func defaultOption(_ plan: Plan) -> Plan.Option? {
        plan.options.first { $0.id == plan.spot.playedClub }
            ?? (plan.spot.atGreen
                ? plan.options.min { abs($0.pattern.medianDistance - plan.spot.toPin) < abs($1.pattern.medianDistance - plan.spot.toPin) }
                : plan.options.first)
    }

    private func build() {
        let records = Dictionary(grouping: allShots.map(\.record).filter { !BagMetrics.isPutter($0.club) && $0.club != "Unknown" }, by: \.club)
        let patterns = records.compactMap { ShotPattern.make(club: $0.key, from: $0.value) }.sorted { $0.club < $1.club }
        let ground = self.ground
        plans = PatternSpot.spots(on: layout).map { spot in
            let options = spot.clubs(from: patterns).map { Plan.Option(pattern: $0, best: BestAim.find($0, from: spot, on: ground)) }
            var shortfall: Int?
            if let played = spot.playedClub, !BagMetrics.isPutter(played), !patterns.contains(where: { $0.club == played }) {
                shortfall = ShotPattern.usableShots(club: played, in: records[played] ?? [])
            }
            return Plan(spot: spot, options: options, playedShortfall: shortfall)
        }
    }

    @ViewBuilder
    private func content(_ plan: Plan, _ option: Plan.Option) -> some View {
        let outcome = PatternOutcome.of(option.pattern, from: plan.spot, aim: aim, on: ground)
        DashboardCard(title: title(plan.spot, option.pattern), subtitle: subtitle(option.pattern), headline: nil, showsChevron: false) {
            ShotPatternCanvas(length: layout.lengthYards, overlay: overlay, spot: plan.spot,
                              pattern: option.pattern, outcome: outcome)
                .frame(height: 356)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            if outcome.hits != nil { legend(plan.spot) }
            clubPicker(plan, selected: option.id)
            aimSlider(plan.spot)
            Text(LocalizedStringKey(caption(plan, scored: outcome.hits != nil)))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .tint(Theme.pine)
        }
        tiles(plan.spot, outcome)
        if let best = option.best { bestAimCard(best, spot: plan.spot) }
    }

    private func title(_ spot: PatternSpot, _ pattern: ShotPattern) -> String {
        "\(pattern.label) from \(Format.yards(spot.toPin) ?? "here")"
    }

    /// Short enough for one line: the card cuts off a longer one.
    private func subtitle(_ pattern: ShotPattern) -> String {
        pattern.isRecent ? "\(pattern.shots.count) practice shots, last 90 days" : "Latest \(pattern.shots.count) practice shots"
    }

    private func legend(_ spot: PatternSpot) -> some View {
        HStack(spacing: 14) {
            key(ShotPatternCanvas.hit, spot.atGreen ? "Green" : "Fairway")
            key(ShotPatternCanvas.miss, "Missed")
            key(ShotPatternCanvas.trouble, "Water or sand")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    private func key(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).overlay(Circle().stroke(Color.black.opacity(0.5), lineWidth: 0.75)).frame(width: 9, height: 9)
            Text(text)
        }
    }

    private func clubPicker(_ plan: Plan, selected: String) -> some View {
        HStack(spacing: 8) {
            ForEach(plan.options) { option in
                let isSelected = option.id == selected
                Button {
                    club = option.id
                    aim = 0
                } label: {
                    Text(option.pattern.label)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(isSelected ? Theme.card : Theme.ink)
                        .background(isSelected ? Theme.pine : Theme.ink.opacity(0.08), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private func aimSlider(_ spot: PatternSpot) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text("Aim").foregroundStyle(Theme.ink)
                Spacer()
                Text(words(aim, spot)).foregroundStyle(Theme.pine)
            }
            .font(.subheadline.weight(.semibold))
            .accessibilityHidden(true)
            Slider(value: Binding(get: { Double(aim) }, set: { aim = Int($0.rounded()) }),
                   in: Double(-spot.maxAim)...Double(spot.maxAim), step: 1)
                .tint(Theme.pine)
                .accessibilityLabel("Aim")
                .accessibilityValue(words(aim, spot))
        }
    }

    private func words(_ aim: Int, _ spot: PatternSpot) -> String {
        if aim == 0 { return spot.atGreen ? "at the pin" : "straight" }
        return "\(abs(aim)) yd \(aim < 0 ? "left" : "right")"
    }

    private func percent(_ share: Double) -> String { "\(Int((share * 100).rounded()))%" }

    @ViewBuilder
    private func tiles(_ spot: PatternSpot, _ outcome: PatternOutcome) -> some View {
        HStack(alignment: .top, spacing: 8) {
            if let hits = outcome.hits, let hitShare = outcome.hitShare, let troubleShare = outcome.troubleShare {
                PatternTile(label: spot.atGreen ? "Green" : "Fairway", value: percent(hitShare), detail: "\(hits) of \(outcome.balls.count)")
                PatternTile(label: "Water or sand", value: percent(troubleShare), detail: "finish there")
            } else {
                let side = Int(outcome.medianSide.rounded())
                PatternTile(label: "Usual side", value: side == 0 ? "Straight" : "\(abs(side)) yd",
                            detail: side == 0 ? "of the pin line" : side < 0 ? "left of the line" : "right of the line")
            }
            if spot.atGreen {
                let past = Int(outcome.pastPin.rounded())
                PatternTile(label: "Usual depth", value: past == 0 ? "Pin high" : "\(abs(past)) yd",
                            detail: past == 0 ? "typical shot" : past < 0 ? "short of the pin" : "past the pin")
            } else {
                PatternTile(label: "Left to pin", value: Format.yards(outcome.toPin) ?? "–", detail: "typical shot")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func bestAimCard(_ best: BestAim, spot: PatternSpot) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Best aim: \(words(best.aim, spot))").font(.subheadline.weight(.bold))
                Text(best.aim == 0 ? "No other aim does clearly better with this club."
                     : "\(percent(best.hitShare)) \(spot.atGreen ? "green" : "fairway"), \(percent(best.troubleShare)) water or sand")
                    .font(.footnote).opacity(0.85)
            }
            .foregroundStyle(.white)
            Spacer(minLength: 0)
            if aim != best.aim {
                Button { withAnimation { aim = best.aim } } label: {
                    Text("Use it")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.black.opacity(0.85))
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(.white, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(Theme.roundHeader, in: RoundedRectangle(cornerRadius: 16))
    }

    private func caption(_ plan: Plan, scored: Bool) -> String {
        var text = "Each dot is a practice shot placed on this hole, half swings left out. The ring holds 8 in 10."
        if let shots = plan.playedShortfall, let played = plan.spot.playedClub {
            text += " You hit \(ClubMetrics.label(played)) here, which has \(shots) of the \(ShotPattern.minimumShots) practice shots it needs."
        }
        if scored {
            text += " Holes are drawn straight, so on a dogleg the aim follows the bend."
            if let source, let url = URL(string: source), url.scheme == "https" {
                text += " Only water and sand mapped by [© OpenStreetMap contributors](\(url.absoluteString)) count."
            }
        } else {
            text += " This hole's \(plan.spot.atGreen ? "green" : "fairway") isn't mapped, so there are no percentages."
        }
        return text
    }
}

/// A small number under the pattern: three fit across a phone.
private struct PatternTile: View {
    let label: String
    let value: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(Theme.score(.title2)).foregroundStyle(Theme.pine)
            Text(detail).font(.caption2).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: Theme.ink.opacity(0.06), radius: 1, y: 1)
        .accessibilityElement(children: .combine)
    }
}

/// The part of the hole the shots finish on, with the shots, the ring
/// around most of them, and the aim.
struct ShotPatternCanvas: View {
    let length: Double
    let overlay: HoleOverlay?
    let spot: PatternSpot
    let pattern: ShotPattern
    let outcome: PatternOutcome

    static let hit = Color.white
    static let miss = Color(red: 0.95, green: 0.76, blue: 0.29)
    static let trouble = Color(red: 0.70, green: 0.15, blue: 0.12)

    /// Frames the landing area, not the aim, so moving the aim moves the
    /// shots and not the hole.
    private func projection(for size: CGSize) -> HoleMapDrawing.Projection {
        let sides = pattern.shots.map { abs($0.side) }.sorted()
        // Room for nearly every shot, without one wild one shrinking the map.
        let reach = sides.isEmpty ? 0 : sides[Int(Double(sides.count - 1) * 0.95)]
        let landing = spot.point(along: pattern.medianDistance, right: 0)
        let width = max(Double(size.width), 1), height = max(Double(size.height), 1)
        var tall = max(spot.atGreen ? 90 : 180, (reach + Double(spot.maxAim) / 2 + 6) * 2 * height / width)
        let centerY: Double
        if spot.atGreen {
            // Both the pin and the usual finish stay in view.
            tall = max(tall, abs(outcome.pastPin) + 70)
            centerY = (spot.pin.y + landing.y) / 2
        } else {
            centerY = landing.y - tall * 0.12
        }
        let centerX = spot.atGreen ? (spot.pin.x + landing.x) / 2 : landing.x
        let scale = height / tall
        return HoleMapDrawing.Projection(scale: scale, centerX: width / 2 - centerX * scale, baseY: height, yMin: centerY - tall / 2)
    }

    var body: some View {
        Canvas { context, size in
            let proj = projection(for: size)
            if let overlay {
                HoleMapDrawing.shapes(overlay, length: length, &context, size: size, proj: proj)
            } else {
                // Unmapped: plain grass, not a made-up fairway to miss.
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(HoleMapDrawing.rough))
            }
            drawYardages(&context, size: size, proj: proj)
            drawRing(&context, proj: proj)
            drawAim(&context, proj: proj)
            drawBalls(&context, proj: proj)
            drawTarget(&context, proj: proj)
            HoleMapDrawing.flag(length: length, &context, proj: proj)
        }
        .accessibilityElement()
        .accessibilityLabel(accessibilitySummary)
    }

    private func drawYardages(_ context: inout GraphicsContext, size: CGSize, proj: HoleMapDrawing.Projection) {
        guard !spot.atGreen else { return }
        for yards in stride(from: 50.0, through: 400, by: 50) {
            let y = proj.point(x: 0, y: length - yards).y
            guard y > 12, y < size.height - 12 else { continue }
            context.draw(Text("\(Int(yards)) to pin").font(.caption2.weight(.semibold)).foregroundStyle(Color.white.opacity(0.85)),
                         at: CGPoint(x: size.width - 8, y: y), anchor: .trailing)
        }
    }

    private func drawRing(_ context: inout GraphicsContext, proj: HoleMapDrawing.Projection) {
        guard let ring = outcome.ring else { return }
        let steps = 72
        let points = (0..<steps).map { step -> CGPoint in
            let t = Double(step) / Double(steps) * 2 * .pi
            let u = cos(t) * ring.major, v = sin(t) * ring.minor
            return proj.point(x: ring.center.x + u * cos(ring.angle) - v * sin(ring.angle),
                              y: ring.center.y + u * sin(ring.angle) + v * cos(ring.angle))
        }
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        context.fill(path, with: .color(.white.opacity(0.2)))
        context.stroke(path, with: .color(.white), lineWidth: 2)
    }

    private func drawAim(_ context: inout GraphicsContext, proj: HoleMapDrawing.Projection) {
        var line = Path()
        line.move(to: proj.point(spot.start))
        line.addLine(to: proj.point(outcome.aimPoint))
        context.stroke(line, with: .color(.black.opacity(0.75)), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
    }

    private func drawBalls(_ context: inout GraphicsContext, proj: HoleMapDrawing.Projection) {
        for ball in outcome.balls {
            let at = proj.point(ball.point)
            let dot = Path(ellipseIn: CGRect(x: at.x - 3.6, y: at.y - 3.6, width: 7.2, height: 7.2))
            let isTrouble = ball.surface == .trouble
            context.fill(dot, with: .color(color(ball.surface)))
            context.stroke(dot, with: .color(isTrouble ? .white : .black.opacity(0.7)), lineWidth: 1)
        }
    }

    private func color(_ surface: PatternGround.Surface?) -> Color {
        switch surface {
        case nil, .green: return Self.hit
        case .fairway: return spot.atGreen ? Self.miss : Self.hit
        case .trouble: return Self.trouble
        case .other: return Self.miss
        }
    }

    private func drawTarget(_ context: inout GraphicsContext, proj: HoleMapDrawing.Projection) {
        let at = proj.point(outcome.aimPoint)
        var cross = Path(ellipseIn: CGRect(x: at.x - 9, y: at.y - 9, width: 18, height: 18))
        for (dx, dy) in [(1.0, 0.0), (-1, 0), (0, 1), (0, -1)] {
            cross.move(to: CGPoint(x: at.x + dx * 5, y: at.y + dy * 5))
            cross.addLine(to: CGPoint(x: at.x + dx * 14, y: at.y + dy * 14))
        }
        context.stroke(cross, with: .color(.black.opacity(0.85)), lineWidth: 2.5)
    }

    private var accessibilitySummary: String {
        var text = "\(pattern.label) pattern, \(pattern.shots.count) practice shots."
        if let hit = outcome.hitShare, let trouble = outcome.troubleShare {
            text += " \(Int((hit * 100).rounded())) percent finish on the \(spot.atGreen ? "green" : "fairway"), \(Int((trouble * 100).rounded())) percent in water or sand."
        }
        return text
    }
}

import SwiftUI
import TrackManKit

/// An overhead map of one hole, drawn straight from tee to pin, with each
/// tracked shot as a line showing how far it went and how far it drifted
/// left or right. When OpenStreetMap has the course, its real greens,
/// fairways, tees, bunkers and water are laid along the hole underneath;
/// otherwise the background is a generic hole.
struct HoleMapCard: View {
    let layout: HoleMapLayout
    var overlay: HoleOverlay?
    /// The OpenStreetMap course the shapes came from; nil for made-up ones.
    var source: String?

    var body: some View {
        DashboardCard(title: "Hole map", subtitle: "Each shot's distance and drift, tee at the bottom", headline: nil, showsChevron: false) {
            HoleMapCanvas(layout: layout, overlay: overlay)
                .frame(height: 440)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .animation(.easeInOut(duration: 0.25), value: overlay != nil)
            Text(LocalizedStringKey(caption))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .tint(Theme.pine)
        }
    }

    private var caption: String {
        var text: String
        if overlay == nil {
            text = "TrackMan doesn't send the hole's shape, so it's drawn straight and the background is generic. Shots aim at the pin from where the last one stopped."
        } else if let source, let url = URL(string: source), url.scheme == "https" {
            text = "Hole shapes from [© OpenStreetMap contributors](\(url.absoluteString)), straightened along the hole so they line up with the shots. Shots aim at the pin from where the last one stopped."
        } else {
            text = "The sample course's shapes are made up. Shots aim at the pin from where the last one stopped."
        }
        if layout.untrackedPutts > 0 {
            text += " \(layout.untrackedPutts) \(layout.untrackedPutts == 1 ? "putt was" : "putts were") entered as a count, not tracked."
        }
        return text
    }
}

struct HoleMapCanvas: View {
    typealias Projection = HoleMapDrawing.Projection

    let layout: HoleMapLayout
    var overlay: HoleOverlay?

    private func projection(for size: CGSize) -> Projection {
        let yMin = -12.0
        let yMax = layout.lengthYards + max(26, layout.overshootYards + 18)
        let lateralNeed = max(layout.maxLateralYards + 14, 34)
        let scale = min(Double(size.height) / (yMax - yMin), (Double(size.width) / 2 - 8) / lateralNeed)
        let used = (yMax - yMin) * scale
        let baseY = Double(size.height) - (Double(size.height) - used) / 2
        return Projection(scale: scale, centerX: Double(size.width) / 2, baseY: baseY, yMin: yMin)
    }

    var body: some View {
        Canvas { context, size in
            let proj = projection(for: size)
            if let overlay {
                HoleMapDrawing.shapes(overlay, length: layout.lengthYards, &context, size: size, proj: proj)
                HoleMapDrawing.centerLine(length: layout.lengthYards, &context, proj: proj)
            } else {
                drawGround(&context, size: size, proj: proj)
            }
            drawMarkers(&context, size: size, proj: proj)
            drawShots(&context, proj: proj)
            HoleMapDrawing.flag(length: layout.lengthYards, &context, proj: proj)
        }
        .accessibilityElement()
        .accessibilityLabel(accessibilitySummary)
    }

    // MARK: Background

    private func drawGround(_ context: inout GraphicsContext, size: CGSize, proj: Projection) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(HoleMapDrawing.rough))
        let length = layout.lengthYards
        let s = proj.scale

        // Fairway on par 4s and 5s: a gently wobbling strip, mown in stripes.
        if (layout.par ?? 4) >= 4, length > 120 {
            let start = min(40.0, length * 0.15)
            let end = length - 22
            let path = fairwayPath(from: start, to: end, halfWidth: 18, proj: proj)
            context.fill(path, with: .color(HoleMapDrawing.fairway))
            var stripes = context
            stripes.clip(to: path)
            var y = start
            var flip = false
            while y < end {
                if flip {
                    let top = proj.point(x: 0, y: min(y + 20, end)).y
                    let bottom = proj.point(x: 0, y: y).y
                    stripes.fill(Path(CGRect(x: 0, y: top, width: size.width, height: bottom - top)), with: .color(HoleMapDrawing.stripe))
                }
                flip.toggle()
                y += 20
            }
            // One fairway bunker on longer holes, for the look.
            if length > 300 {
                let at = proj.point(x: 22, y: length - 150)
                context.fill(Path(ellipseIn: CGRect(x: at.x - 7 * s, y: at.y - 5 * s, width: 14 * s, height: 10 * s)), with: .color(HoleMapDrawing.sand))
            }
        } else {
            // Par 3: a short apron in front of the green.
            let apron = proj.point(x: 0, y: length - 22)
            context.fill(Path(ellipseIn: CGRect(x: apron.x - 12 * s, y: apron.y - 8 * s, width: 24 * s, height: 16 * s)), with: .color(HoleMapDrawing.fairway))
        }

        // Tee box.
        let teeCenter = proj.point(x: 0, y: 0)
        context.fill(Path(roundedRect: CGRect(x: teeCenter.x - 7 * s, y: teeCenter.y - 4 * s, width: 14 * s, height: 8 * s), cornerRadius: 2),
                     with: .color(HoleMapDrawing.tee))

        // Green, fringe and a greenside bunker.
        let pin = proj.point(x: 0, y: length)
        context.fill(Path(ellipseIn: CGRect(x: pin.x - 17 * s, y: pin.y - 15 * s, width: 34 * s, height: 30 * s)), with: .color(HoleMapDrawing.fringe))
        context.fill(Path(ellipseIn: CGRect(x: pin.x - 15 * s, y: pin.y - 13 * s, width: 30 * s, height: 26 * s)), with: .color(HoleMapDrawing.green))
        let trap = proj.point(x: -19, y: length - 10)
        context.fill(Path(ellipseIn: CGRect(x: trap.x - 5 * s, y: trap.y - 8 * s, width: 10 * s, height: 16 * s)), with: .color(HoleMapDrawing.sand))

        // The tee-to-pin line the shots are measured against.
        var line = Path()
        line.move(to: teeCenter)
        line.addLine(to: pin)
        context.stroke(line, with: .color(.white.opacity(0.25)), style: StrokeStyle(lineWidth: 1, dash: [3, 5]))
    }

    private func fairwayPath(from start: Double, to end: Double, halfWidth: Double, proj: Projection) -> Path {
        let steps = 24
        var left: [CGPoint] = []
        var right: [CGPoint] = []
        for i in 0...steps {
            let y = start + (end - start) * Double(i) / Double(steps)
            let t = Double(i) / Double(steps)
            // Narrow at the ends, a slight sway in the middle.
            let taper = min(1, min(t, 1 - t) * 6 + 0.35)
            let sway = sin(t * .pi * 1.4) * 4
            left.append(proj.point(x: sway - halfWidth * taper, y: y))
            right.append(proj.point(x: sway + halfWidth * taper, y: y))
        }
        var path = Path()
        path.addLines(left + right.reversed())
        path.closeSubpath()
        return path
    }

    /// Yardage lines across the hole at 100, 150 and 200 to the pin.
    private func drawMarkers(_ context: inout GraphicsContext, size: CGSize, proj: Projection) {
        for yards in [100.0, 150.0, 200.0, 250.0] where yards < layout.lengthYards - 30 {
            let y = layout.lengthYards - yards
            let a = proj.point(x: -26, y: y)
            let b = proj.point(x: 26, y: y)
            var path = Path()
            path.move(to: a)
            path.addLine(to: b)
            context.stroke(path, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            context.draw(Text("\(Int(yards))").font(.caption2.weight(.semibold)).foregroundStyle(Color.white.opacity(0.75)),
                         at: CGPoint(x: b.x + 4, y: b.y), anchor: .leading)
        }
    }

    // MARK: Shots

    private func drawShots(_ context: inout GraphicsContext, proj: Projection) {
        let pin = layout.pin
        for shot in layout.shots {
            let a = proj.point(shot.start)
            let b = proj.point(shot.end)
            var path = Path()
            path.move(to: a)
            if shot.isPutt {
                path.addLine(to: b)
                context.stroke(path, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                continue
            }
            // Bend the line so it leaves on the aim line and curves to where
            // it finished: the drift reads as lateral movement.
            let gap = max(0.01, hypot(pin.x - shot.start.x, pin.y - shot.start.y))
            let travelled = hypot(shot.end.x - shot.start.x, shot.end.y - shot.start.y)
            let control = HolePoint(x: shot.start.x + (pin.x - shot.start.x) / gap * travelled * 0.6,
                                    y: shot.start.y + (pin.y - shot.start.y) / gap * travelled * 0.6)
            path.addQuadCurve(to: b, control: proj.point(control))
            context.stroke(path, with: .color(.black.opacity(0.25)), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }

        // Ball markers and labels on top of every line.
        for shot in layout.shots where !shot.holed || !shot.isPutt {
            let b = proj.point(shot.end)
            let radius = 8.0
            context.fill(Path(ellipseIn: CGRect(x: b.x - radius, y: b.y - radius, width: radius * 2, height: radius * 2)), with: .color(.white))
            context.stroke(Path(ellipseIn: CGRect(x: b.x - radius, y: b.y - radius, width: radius * 2, height: radius * 2)),
                           with: .color(Theme.pine), lineWidth: 1.5)
            context.draw(Text("\(shot.number)").font(.caption2.weight(.bold)).foregroundStyle(Theme.pine), at: b)
            if !shot.isPutt, let label = label(for: shot) {
                // Labels go on the open side: right of balls left of center.
                let onRight = shot.end.x <= 0
                context.draw(Text(label).font(.caption2.weight(.semibold)).foregroundStyle(Color.white),
                             at: CGPoint(x: b.x + (onRight ? radius + 4 : -radius - 4), y: b.y),
                             anchor: onRight ? .leading : .trailing)
            }
        }
    }

    private func label(for shot: HoleMapShot) -> String? {
        var parts: [String] = []
        if let distance = shot.distanceYards, distance >= 1 { parts.append("\(Int(distance.rounded())) yd") }
        if let side = shot.sideYards, abs(side) >= 1 {
            parts.append("\(Int(abs(side).rounded())) \(side > 0 ? "R" : "L")")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var accessibilitySummary: String {
        let shots = layout.shots.filter { !$0.isPutt }.compactMap { shot -> String? in
            guard let label = label(for: shot) else { return nil }
            return "Shot \(shot.number): \(label.replacingOccurrences(of: " R", with: " right").replacingOccurrences(of: " L", with: " left"))"
        }
        let shapes = overlay == nil ? "" : "Drawn over the hole's mapped greens, fairways and hazards. "
        return "Hole map, \(Int(layout.lengthYards.rounded())) yards. " + shapes + shots.joined(separator: ". ")
    }
}

/// The course itself, drawn the same way under shot traces and patterns.
enum HoleMapDrawing {
    static let rough = Color(red: 0.33, green: 0.52, blue: 0.29)
    static let fairway = Color(red: 0.47, green: 0.69, blue: 0.36)
    static let stripe = Color(red: 0.51, green: 0.73, blue: 0.39)
    static let green = Color(red: 0.55, green: 0.80, blue: 0.43)
    static let fringe = Color(red: 0.50, green: 0.75, blue: 0.40)
    static let sand = Color(red: 0.93, green: 0.87, blue: 0.70)
    static let tee = Color(red: 0.58, green: 0.80, blue: 0.47)
    static let water = Color(red: 0.38, green: 0.62, blue: 0.80)
    static let sandEdge = Color(red: 0.80, green: 0.72, blue: 0.52)

    /// Maps hole yards to points in the canvas.
    struct Projection {
        let scale: Double
        let centerX: Double
        let baseY: Double
        let yMin: Double

        func point(_ p: HolePoint) -> CGPoint {
            CGPoint(x: centerX + p.x * scale, y: baseY - (p.y - yMin) * scale)
        }

        func point(x: Double, y: Double) -> CGPoint { point(HolePoint(x: x, y: y)) }
    }

    /// The hole's mapped shapes: water, then fairways mown in stripes, tees,
    /// greens with a fringe, and bunkers on top.
    static func shapes(_ overlay: HoleOverlay, length: Double, _ context: inout GraphicsContext, size: CGSize, proj: Projection) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(rough))
        func path(_ shape: HoleOverlayShape) -> Path {
            var path = Path()
            path.addLines(shape.points.map { proj.point($0) })
            path.closeSubpath()
            return path
        }
        for shape in overlay.shapes(of: .water) {
            context.fill(path(shape), with: .color(water))
        }
        var fairways = Path()
        for shape in overlay.shapes(of: .fairway) { fairways.addPath(path(shape)) }
        context.fill(fairways, with: .color(fairway))
        var stripes = context
        stripes.clip(to: fairways)
        var y = -20.0
        var flip = false
        while y < length + 60 {
            if flip {
                let top = proj.point(x: 0, y: y + 20).y
                let bottom = proj.point(x: 0, y: y).y
                stripes.fill(Path(CGRect(x: 0, y: top, width: size.width, height: bottom - top)), with: .color(stripe))
            }
            flip.toggle()
            y += 20
        }
        for shape in overlay.shapes(of: .tee) {
            context.fill(path(shape), with: .color(tee))
        }
        for shape in overlay.shapes(of: .green) {
            let outline = path(shape)
            context.stroke(outline, with: .color(fringe), lineWidth: max(2, 2 * proj.scale))
            context.fill(outline, with: .color(green))
        }
        for shape in overlay.shapes(of: .bunker) {
            let outline = path(shape)
            context.fill(outline, with: .color(sand))
            context.stroke(outline, with: .color(sandEdge), lineWidth: 0.75)
        }
    }

    /// The tee-to-pin line the shots are measured against.
    static func centerLine(length: Double, _ context: inout GraphicsContext, proj: Projection) {
        var line = Path()
        line.move(to: proj.point(x: 0, y: 0))
        line.addLine(to: proj.point(x: 0, y: length))
        context.stroke(line, with: .color(.white.opacity(0.25)), style: StrokeStyle(lineWidth: 1, dash: [3, 5]))
    }

    static func flag(length: Double, _ context: inout GraphicsContext, proj: Projection) {
        let pin = proj.point(x: 0, y: length)
        var pole = Path()
        pole.move(to: pin)
        pole.addLine(to: CGPoint(x: pin.x, y: pin.y - 26))
        context.stroke(pole, with: .color(.white), lineWidth: 1.5)
        var flag = Path()
        flag.move(to: CGPoint(x: pin.x, y: pin.y - 26))
        flag.addLine(to: CGPoint(x: pin.x + 14, y: pin.y - 21))
        flag.addLine(to: CGPoint(x: pin.x, y: pin.y - 16))
        flag.closeSubpath()
        context.fill(flag, with: .color(Theme.flag))
        context.fill(Path(ellipseIn: CGRect(x: pin.x - 2.5, y: pin.y - 2.5, width: 5, height: 5)), with: .color(.black.opacity(0.6)))
    }
}

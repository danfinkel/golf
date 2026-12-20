import Foundation

/// Made-up OpenStreetMap-style shapes for the demo course, so demo mode
/// (and the acceptance test) shows hole maps with real-looking greens,
/// fairways, bunkers and water. Built from the demo course's layout, with
/// a few doglegs so the straightening is exercised too.
public enum DemoCourseShapes {
    public static let shapes: CourseShapes = build()

    static func build() -> CourseShapes {
        var holes: [CourseShapes.Hole] = []
        var features: [CourseShapes.Feature] = []
        let m = 1 / Units.yardsPerMeter

        for (index, hole) in DemoGenerator.layout.enumerated() {
            let number = index + 1
            let length = hole.yards * m
            let tee = Vec(x: Double(index) * 150, y: 0)
            // Some par 4s and 5s bend left or right 60% of the way up.
            let bend: Double = hole.par == 3 ? 0 : [0.0, -0.35, 0.3][index % 3]
            let corner = tee + Vec(x: 0, y: length * 0.6)
            let green = corner + Vec(x: sin(bend), y: cos(bend)) * (length * 0.4)
            let line = bend == 0 ? [tee, green] : [tee, corner, green]
            holes.append(CourseShapes.Hole(ref: "\(number)", par: hole.par, line: line.map { [$0.x, $0.y] }))

            let path = Polyline(line)
            func add(_ kind: CourseShapes.Kind, _ points: [Vec]) {
                features.append(CourseShapes.Feature(kind: kind, ring: points.map { [round($0.x * 10) / 10, round($0.y * 10) / 10] }))
            }

            if hole.par >= 4 {
                let start = length * 0.17
                let end = length - 24
                add(.fairway, path.strip(from: start, to: end, halfWidth: 16, sway: Double(index % 2 == 0 ? 3 : -3)))
                // A fairway bunker where drives land, alternating sides.
                add(.bunker, path.ellipse(along: 215 * m, lateral: index % 2 == 0 ? 19 : -19, across: 6, up: 11))
            } else {
                add(.fairway, path.ellipse(along: length - 26, lateral: 0, across: 11, up: 9))
            }
            add(.tee, path.ellipse(along: -2, lateral: 0, across: 7, up: 5, sides: 4))
            add(.green, path.ellipse(along: length + 2, lateral: 0, across: 15, up: 13))
            add(.bunker, path.ellipse(along: length - 4, lateral: -19, across: 5, up: 8))
            if index % 2 == 1 {
                add(.bunker, path.ellipse(along: length + 8, lateral: 18, across: 6, up: 5))
            }
            if [3, 7, 12].contains(index) {
                add(.water, path.ellipse(along: length * 0.45, lateral: -38, across: 16, up: 45))
            }
            if index == 15 {
                add(.water, path.ellipse(along: length - 40, lateral: 4, across: 22, up: 11))
            }
        }
        return CourseShapes(holes: holes, features: features, source: nil)
    }
}

private extension Polyline {
    /// The point `along` meters up the line and `lateral` meters right of it.
    func frame(along: Double, lateral: Double) -> Vec {
        var i = 0
        while i < points.count - 2, along > starts[i + 1] { i += 1 }
        let a = points[i], b = points[i + 1]
        let d = b - a
        let unit = d * (1 / max(d.length, 0.01))
        let right = Vec(x: unit.y, y: -unit.x)
        return a + unit * (along - starts[i]) + right * lateral
    }

    func ellipse(along: Double, lateral: Double, across: Double, up: Double, sides: Int = 20) -> [Vec] {
        (0..<sides).map { step in
            let angle = Double(step) / Double(sides) * 2 * .pi + (sides == 4 ? .pi / 4 : 0)
            return frame(along: along + sin(angle) * up, lateral: lateral + cos(angle) * across)
        }
    }

    /// A fairway: wide in the middle, narrower at the ends, with a sway.
    func strip(from start: Double, to end: Double, halfWidth: Double, sway: Double) -> [Vec] {
        let steps = 30
        var left: [Vec] = [], right: [Vec] = []
        for step in 0...steps {
            let t = Double(step) / Double(steps)
            let along = start + (end - start) * t
            let width = halfWidth * min(1, min(t, 1 - t) * 5 + 0.45)
            let middle = sin(t * .pi * 1.5) * sway
            left.append(frame(along: along, lateral: middle - width))
            right.append(frame(along: along, lateral: middle + width))
        }
        return left + right.reversed()
    }
}

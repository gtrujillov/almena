import SwiftUI

/// Who keeps you company while an agent works. Drawn with lines, in the colors of the theme.
enum Companion: String, CaseIterable {
    case dots, skater, surfer, golfer, basketball, weights
    static let key = "companion"

    var name: String {
        switch self {
        case .dots: return L("Dots")
        case .skater: return L("Kickflip")
        case .surfer: return L("Surfer")
        case .golfer: return L("Golfer")
        case .basketball: return L("Basketball")
        case .weights: return L("Weightlifting")
        }
    }
    /// Seconds of one repetition.
    var length: Double {
        switch self {
        case .dots: return 1
        case .skater: return 1.7
        case .surfer: return 0.62
        case .golfer: return 2.6
        case .basketball: return 1.1
        case .weights: return 3.2
        }
    }
}

/// A person made of a few points. The unit is their height, the ground is 0 and up is positive.
struct Pose: Equatable {
    var hip: CGPoint
    var neck: CGPoint
    var hands: [CGPoint]
    var feet: [CGPoint]
    /// Which way elbows and knees bend.
    var elbows: [CGFloat] = [1, -1]
    var knees: [CGFloat] = [1, -1]

    /// The joint between two bones of the same length, or the middle if they do not reach.
    static func joint(_ a: CGPoint, _ b: CGPoint, bone: CGFloat, side: CGFloat) -> CGPoint {
        let dx = b.x - a.x, dy = b.y - a.y, distance = max(0.001, hypot(dx, dy))
        let height = max(0, bone * bone - distance * distance / 4).squareRoot() * side
        return CGPoint(x: (a.x + b.x) / 2 - dy / distance * height, y: (a.y + b.y) / 2 + dx / distance * height)
    }
}

/// A value that changes at given moments of the repetition, softly.
func keyed(_ time: Double, _ keys: [(Double, Double)]) -> CGFloat {
    guard let next = keys.firstIndex(where: { $0.0 >= time }), next > 0 else { return keys.first { $0.0 >= time }?.1 ?? keys.last?.1 ?? 0 }
    let (from, a) = keys[next - 1], (to, b) = keys[next], part = (time - from) / max(0.0001, to - from)
    return a + (b - a) * part * part * (3 - 2 * part)
}

struct CompanionView: View {
    let companion: Companion
    let palette: Palette
    var height: CGFloat = 34
    var paused = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: paused || still)) { context in
            let time = still ? 0 : context.date.timeIntervalSinceReferenceDate
            Canvas { canvas, size in
                Stage(canvas: canvas, size: size, palette: palette)
                    .draw(companion, at: (time / companion.length).truncatingRemainder(dividingBy: 1))
            }
        }
        .frame(width: height * 1.7, height: height).accessibilityHidden(true)
    }
}

struct Stage {
    let canvas: GraphicsContext
    let size: CGSize
    let palette: Palette

    /// The drawing is 1.4 high, so there is room to jump.
    private var unit: CGFloat { size.height / 1.4 }
    private var ink: GraphicsContext.Shading { .color(palette.text) }
    private var accent: GraphicsContext.Shading { .color(palette.tint) }
    private func place(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: size.width / 2 + x * unit, y: size.height - (y + 0.06) * unit) }
    private func place(_ point: CGPoint) -> CGPoint { place(point.x, point.y) }

    private func line(_ points: [CGPoint], _ width: CGFloat = 0.075, _ color: GraphicsContext.Shading? = nil) {
        var path = Path()
        path.addLines(points.map(place))
        canvas.stroke(path, with: color ?? ink, style: StrokeStyle(lineWidth: width * unit, lineCap: .round, lineJoin: .round))
    }
    private func disc(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ color: GraphicsContext.Shading? = nil) {
        let center = place(x, y), r = radius * unit
        canvas.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)), with: color ?? ink)
    }
    private func ground(_ shift: CGFloat = 0, dashes: Bool = false) {
        let width = size.width / unit / 2
        guard dashes else { line([CGPoint(x: -width, y: -0.03), CGPoint(x: width, y: -0.03)], 0.025, .color(palette.text.opacity(0.3))); return }
        for index in -4...4 {
            let x = CGFloat(index) * 0.42 - shift * 0.42
            line([CGPoint(x: x, y: -0.03), CGPoint(x: x + 0.2, y: -0.03)], 0.025, .color(palette.text.opacity(0.35)))
        }
    }

    private func person(_ pose: Pose, arms: Bool = true) {
        for index in 0..<2 { line([pose.hip, Pose.joint(pose.hip, pose.feet[index], bone: 0.24, side: pose.knees[index]), pose.feet[index]]) }
        line([pose.hip, pose.neck], 0.09)
        if arms { self.arms(pose) }
        let dx = pose.neck.x - pose.hip.x, dy = pose.neck.y - pose.hip.y, length = max(0.001, hypot(dx, dy))
        disc(pose.neck.x + dx / length * 0.13, pose.neck.y + dy / length * 0.13, 0.095)
    }
    private func arms(_ pose: Pose) {
        for index in 0..<2 { line([pose.neck, Pose.joint(pose.neck, pose.hands[index], bone: 0.18, side: pose.elbows[index]), pose.hands[index]], 0.06) }
    }

    func draw(_ companion: Companion, at t: Double) {
        switch companion {
        case .dots: break
        case .skater: skater(t)
        case .surfer: surfer(t)
        case .golfer: golfer(t)
        case .basketball: basketball(t)
        case .weights: weights(t)
        }
    }

    private func skater(_ t: Double) {
        ground(CGFloat((t * 5).truncatingRemainder(dividingBy: 1)), dashes: true)
        let hip = keyed(t, [(0, 0.56), (0.2, 0.40), (0.32, 0.66), (0.48, 0.82), (0.64, 0.68), (0.74, 0.42), (0.9, 0.56), (1, 0.56)])
        let deck = keyed(t, [(0, 0.09), (0.24, 0.09), (0.46, 0.30), (0.68, 0.09), (1, 0.09)])
        let feet = keyed(t, [(0, 0.13), (0.24, 0.13), (0.34, 0.32), (0.48, 0.52), (0.60, 0.32), (0.68, 0.13), (1, 0.13)])
        let tilt = keyed(t, [(0, 0), (0.24, 0), (0.31, 0.42), (0.42, 0), (1, 0)])
        let turn = keyed(t, [(0, 0), (0.3, 0), (0.6, 2 * .pi), (1, 2 * .pi)])
        let spread = keyed(t, [(0, 0.30), (0.2, 0.22), (0.48, 0.42), (0.74, 0.40), (1, 0.30)])

        // From the side, the deck shows its face while it flips and its wheels change sides.
        let half: CGFloat = 0.36, face = abs(sin(turn)) * 0.09
        func on(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * cos(tilt) - y * sin(tilt), y: deck + x * sin(tilt) + y * cos(tilt)) }
        for x in [-0.2, 0.2] as [CGFloat] { let wheel = on(x, -0.06 * cos(turn)); disc(wheel.x, wheel.y, 0.042) }
        line([on(-half, 0.05), on(-half + 0.1, 0), on(half - 0.1, 0), on(half, 0.05)], 0.05 + face, accent)

        person(Pose(hip: CGPoint(x: -0.02, y: hip), neck: CGPoint(x: 0.05, y: hip + 0.30),
                    hands: [CGPoint(x: -spread, y: hip + 0.24 + spread * 0.4), CGPoint(x: spread + 0.06, y: hip + 0.20 + spread * 0.4)],
                    feet: [CGPoint(x: -0.17, y: feet + 0.02), CGPoint(x: 0.18, y: feet + 0.02)], elbows: [1, -1], knees: [-1, 1]))
    }

    private func surfer(_ t: Double) {
        ground(CGFloat((t * 2).truncatingRemainder(dividingBy: 1)), dashes: true)
        func foot(_ phase: Double) -> CGPoint {
            let angle = phase * 2 * .pi
            return CGPoint(x: -0.06 + 0.25 * cos(angle), y: 0.02 + max(0, -0.20 * sin(angle)))
        }
        let bounce = 0.03 * CGFloat(abs(sin(t * 2 * .pi))), hip = CGPoint(x: -0.04, y: 0.46 + bounce), neck = CGPoint(x: 0.04, y: 0.76 + bounce)
        let pose = Pose(hip: hip, neck: neck, hands: [CGPoint(x: 0.22, y: 0.56 + bounce), CGPoint(x: -0.12, y: 0.54 + bounce)],
                        feet: [foot(t), foot(t + 0.5)], elbows: [1, 1], knees: [1, 1])
        person(pose, arms: false)
        // The board goes under the arms, with its nose up.
        var board = Path()
        let middle = 0.58 + bounce
        board.move(to: place(-0.66, middle - 0.06))
        board.addQuadCurve(to: place(0.74, middle + 0.08), control: place(0.05, middle + 0.17))
        board.addQuadCurve(to: place(-0.66, middle - 0.06), control: place(0.05, middle - 0.15))
        canvas.fill(board, with: accent)
        line([CGPoint(x: -0.56, y: middle - 0.05), CGPoint(x: 0.6, y: middle + 0.055)], 0.018, .color(palette.canvas))
        arms(pose)
    }

    private func golfer(_ t: Double) {
        ground()
        // Angles from straight down. The club goes further than the arms.
        let arm = keyed(t, [(0, 0.12), (0.12, 0.12), (0.42, -2.2), (0.48, -2.2), (0.56, 0.12), (0.66, 2.3), (0.86, 2.3), (1, 0.12)])
        let club = keyed(t, [(0, 0.22), (0.12, 0.22), (0.42, -3.9), (0.48, -3.9), (0.56, 0.22), (0.66, 3.9), (0.86, 3.9), (1, 0.22)])
        let shift = keyed(t, [(0, 0), (0.42, -0.05), (0.62, 0.07), (0.86, 0.07), (1, 0)])
        let hip = CGPoint(x: -0.22 + shift, y: 0.46), neck = CGPoint(x: -0.18 + shift * 0.6, y: 0.76)
        let hands = CGPoint(x: neck.x + 0.31 * sin(arm), y: neck.y - 0.31 * cos(arm))
        let end = CGPoint(x: hands.x + 0.46 * sin(club), y: max(0.02, hands.y - 0.46 * cos(club)))
        line([hands, end], 0.035, accent)
        disc(end.x, end.y, 0.045, accent)
        person(Pose(hip: hip, neck: neck, hands: [hands, CGPoint(x: hands.x + 0.02, y: hands.y + 0.03)],
                    feet: [CGPoint(x: -0.38, y: 0.02), CGPoint(x: -0.06, y: 0.02)], elbows: [1, -1], knees: [-1, 1]))
        if t < 0.56 { disc(0.02, 0.025, 0.04, accent) } else if t < 0.8 {
            let flight = CGFloat((t - 0.56) / 0.24)
            disc(0.02 + 1.2 * flight, 0.03 + 1.5 * flight - 0.7 * flight * flight, 0.04, accent)
        }
    }

    private func basketball(_ t: Double) {
        ground()
        // Two bounces for each repetition: one on each side.
        let half = (t * 2).truncatingRemainder(dividingBy: 1), side: CGFloat = t < 0.5 ? 1 : -1
        let drop = CGFloat(abs(cos(half * .pi))), ball = CGPoint(x: side * CGFloat(0.34 * (1 - 2 * half)) * -1, y: 0.10 + 0.40 * drop * drop)
        let low = 0.42 + 0.03 * drop
        func hand(_ which: CGFloat) -> CGPoint {
            let near = max(0, 1 - abs(ball.x - which * 0.34) / 0.34)
            return CGPoint(x: which * 0.34, y: 0.52 + 0.10 * (1 - near) + max(0, ball.y - 0.42) * near)
        }
        person(Pose(hip: CGPoint(x: 0, y: low), neck: CGPoint(x: 0, y: low + 0.31), hands: [hand(-1), hand(1)],
                    feet: [CGPoint(x: -0.27, y: 0.02), CGPoint(x: 0.27, y: 0.02)], elbows: [-1, 1], knees: [-1, 1]))
        disc(ball.x, ball.y, 0.10, accent)
    }

    private func weights(_ t: Double) {
        ground()
        let bar = keyed(t, [(0, 0.17), (0.08, 0.17), (0.28, 0.60), (0.38, 0.60), (0.52, 1.14), (0.76, 1.14), (0.90, 0.17), (1, 0.17)])
        let hip = keyed(t, [(0, 0.27), (0.08, 0.27), (0.22, 0.46), (0.28, 0.36), (0.38, 0.38), (0.48, 0.47), (0.76, 0.47), (0.90, 0.27), (1, 0.27)])
        let shake: CGFloat = t > 0.54 && t < 0.74 ? 0.008 * CGFloat(sin(t * 160)) : 0
        line([CGPoint(x: -0.58, y: bar + shake), CGPoint(x: 0.58, y: bar - shake)], 0.035, accent)
        for x in [-0.56, -0.47, 0.47, 0.56] as [CGFloat] {
            let reach: CGFloat = abs(x) > 0.5 ? 0.09 : 0.14
            line([CGPoint(x: x, y: bar - reach), CGPoint(x: x, y: bar + reach)], 0.065, accent)
        }
        person(Pose(hip: CGPoint(x: 0, y: hip), neck: CGPoint(x: 0, y: hip + 0.30), hands: [CGPoint(x: -0.24, y: bar), CGPoint(x: 0.24, y: bar)],
                    feet: [CGPoint(x: -0.19, y: 0.02), CGPoint(x: 0.19, y: 0.02)], elbows: [-1, 1], knees: [-1, 1]))
    }
}

import AppKit
import simd

/// What the grains draw. Each one is painted once in a small bitmap, and its pixels become places.
enum TourShape: Hashable {
    case dust, mark(lit: Bool), towers(lit: Int?), cross, check, shield, wall

    private static let width = 1200, height = 600
    /// The center of the drawings, a bit above the middle, to leave room for the words.
    static let lift: Float = 0.36

    /// Where the light is, in the coordinates of the scene.
    var lamp: SIMD2<Float> {
        switch self {
        case .mark: return Self.cursor(in: Self.markBox)
        case .towers(let lit): return Self.cursor(in: Self.towerBox(lit ?? 1))
        default: return SIMD2(0, Self.lift)
        }
    }

    // The drawing measures 4 × 2, with the origin in its center.
    private static let markBox = CGRect(x: -0.52, y: -0.52, width: 1.04, height: 1.04)
    static func towerBox(_ index: Int) -> CGRect { CGRect(x: -0.30 + CGFloat(index - 1) * 0.86, y: -0.30, width: 0.60, height: 0.60) }
    private static func cursor(in box: CGRect) -> SIMD2<Float> {
        let point = CGPoint(x: 63.5, y: 71.5).applying(AlmenaWall.fit(box))
        return SIMD2(Float(point.x), lift - Float(point.y))
    }

    private func paint(_ context: CGContext, lights: Bool) {
        func wall(_ box: CGRect, lit: Bool) {
            if lights {
                guard lit else { return }
                context.addPath(AlmenaLight().path(in: box).cgPath)
                context.fillPath()
            } else {
                context.addPath(AlmenaWall().path(in: box).cgPath)
                context.fillPath(using: .evenOdd)
                if !lit { context.addPath(AlmenaLight().path(in: box).cgPath); context.setAlpha(0.35); context.fillPath(); context.setAlpha(1) }
            }
        }
        func stroke(_ lines: [[CGPoint]], _ thick: CGFloat) {
            guard !lights else { return }
            context.setLineWidth(thick)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            for line in lines { context.addLines(between: line) }
            context.strokePath()
        }
        switch self {
        case .dust: break
        case .mark(let lit): wall(Self.markBox, lit: lit)
        case .towers(let lit): for index in 0..<3 { wall(Self.towerBox(index), lit: lit == index) }
        case .cross:
            stroke([[CGPoint(x: -0.30, y: -0.30), CGPoint(x: 0.30, y: 0.30)], [CGPoint(x: 0.30, y: -0.30), CGPoint(x: -0.30, y: 0.30)]], 0.15)
        case .check:
            stroke([[CGPoint(x: -0.40, y: 0.02), CGPoint(x: -0.12, y: 0.32), CGPoint(x: 0.42, y: -0.32)]], 0.15)
        case .shield:
            guard !lights else { return }
            let shield = CGMutablePath()
            shield.move(to: CGPoint(x: 0, y: -0.52))
            shield.addCurve(to: CGPoint(x: 0.42, y: -0.34), control1: CGPoint(x: 0.12, y: -0.42), control2: CGPoint(x: 0.28, y: -0.35))
            shield.addCurve(to: CGPoint(x: 0, y: 0.52), control1: CGPoint(x: 0.46, y: 0.10), control2: CGPoint(x: 0.26, y: 0.40))
            shield.addCurve(to: CGPoint(x: -0.42, y: -0.34), control1: CGPoint(x: -0.26, y: 0.40), control2: CGPoint(x: -0.46, y: 0.10))
            shield.addCurve(to: CGPoint(x: 0, y: -0.52), control1: CGPoint(x: -0.28, y: -0.35), control2: CGPoint(x: -0.12, y: -0.42))
            context.translateBy(x: 0, y: -0.07)
            context.scaleBy(x: 0.76, y: 0.76)
            context.addPath(shield)
            context.setLineWidth(0.055)
            context.strokePath()
            // The battlement is what it protects.
            context.addPath(AlmenaWall().path(in: CGRect(x: -0.25, y: -0.28, width: 0.50, height: 0.50)).cgPath)
            context.fillPath(using: .evenOdd)
        case .wall:
            guard !lights else { return }
            context.fill(CGRect(x: -2, y: 0.74, width: 4, height: 0.26))
            for index in -7...7 { context.fill(CGRect(x: CGFloat(index) * 0.29 - 0.085, y: 0.58, width: 0.17, height: 0.17)) }
        }
    }

    /// The painted pixels, in the coordinates of the scene.
    private func points(lights: Bool) -> [SIMD2<Float>] {
        var pixels = [UInt8](repeating: 0, count: Self.width * Self.height)
        pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: Self.width, height: Self.height, bitsPerComponent: 8,
                                          bytesPerRow: Self.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            context.setFillColor(gray: 1, alpha: 1)
            context.setStrokeColor(gray: 1, alpha: 1)
            // Like the paths of the interface, y grows downwards.
            context.translateBy(x: CGFloat(Self.width) / 2, y: CGFloat(Self.height) / 2)
            context.scaleBy(x: CGFloat(Self.width) / 4, y: -CGFloat(Self.height) / 2)
            paint(context, lights: lights)
        }
        var result: [SIMD2<Float>] = []
        for index in pixels.indices where pixels[index] > 0 {
            // Faint pixels receive fewer grains.
            if pixels[index] < 128, index % 3 != 0 { continue }
            result.append(SIMD2((Float(index % Self.width) + 0.5) / Float(Self.width) * 4 - 2, 1 - (Float(index / Self.width) + 0.5) / Float(Self.height) * 2 + (self == .wall ? 0 : Self.lift)))
        }
        return result
    }

    /// One goal for each grain: its place and what it is (0 wall, 1 light, 2 dust).
    func goals(_ count: Int) -> [SIMD4<Float>] {
        var random = Dice(state: 0x9E37)
        let walls = points(lights: false), lights = points(lights: true)
        return (0..<count).map { index in
            let share = Float(index % 100) / 100
            let jitter = SIMD2(random.next() - 0.5, random.next() - 0.5) * 0.004, depth = random.next() - 0.5
            func pick(_ list: [SIMD2<Float>], _ z: Float, _ kind: Float) -> SIMD4<Float> {
                let place = list[min(list.count - 1, Int(random.next() * Float(list.count)))] + jitter
                return SIMD4(place.x, place.y, z, kind)
            }
            if !walls.isEmpty, share < 0.86 {
                if !lights.isEmpty, share < 0.04 { return pick(lights, depth * 0.05 + 0.04, 1) }
                return pick(walls, depth * 0.16, 0)
            }
            return SIMD4(random.next() * 4 - 2, random.next() * 2.4 - 1.2, depth * 1.6, 2)
        }
    }

    /// Always the same numbers, so every start looks as it was designed.
    struct Dice {
        var state: UInt64
        mutating func next() -> Float {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Float((state >> 33) & 0xFFFFFF) / Float(0x1000000)
        }
    }
}

import SwiftUI

/// A battlement with a prompt carved in it. The cursor is its light: it turns on when someone needs you.
struct AlmenaWall: Shape {
    func path(in rect: CGRect) -> Path {
        let wall = CGMutablePath()
        let outline: [CGPoint] = [
            CGPoint(x: 8, y: 89), CGPoint(x: 8, y: 15), CGPoint(x: 28, y: 15), CGPoint(x: 28, y: 32), CGPoint(x: 40, y: 32),
            CGPoint(x: 40, y: 15), CGPoint(x: 60, y: 15), CGPoint(x: 60, y: 32), CGPoint(x: 72, y: 32), CGPoint(x: 72, y: 15),
            CGPoint(x: 92, y: 15), CGPoint(x: 92, y: 89)
        ]
        wall.move(to: CGPoint(x: 50, y: 89))
        for (index, corner) in outline.enumerated() {
            let next = index + 1 < outline.count ? outline[index + 1] : CGPoint(x: 50, y: 89)
            wall.addArc(tangent1End: corner, tangent2End: next, radius: index == 0 || index == outline.count - 1 ? 7 : 3.5)
        }
        wall.closeSubpath()
        let prompt = CGMutablePath()
        prompt.addLines(between: [CGPoint(x: 27, y: 47), CGPoint(x: 41, y: 60), CGPoint(x: 27, y: 73)])
        wall.addPath(prompt.copy(strokingWithWidth: 9, lineCap: .round, lineJoin: .round, miterLimit: 1)
            .normalized(using: .winding))
        wall.addPath(AlmenaLight.cursor)
        return Path(wall).applying(Self.fit(rect))
    }

    static func fit(_ rect: CGRect) -> CGAffineTransform {
        let scale = min(rect.width, rect.height) / 100
        return CGAffineTransform(translationX: rect.midX - 50 * scale, y: rect.midY - 52 * scale).scaledBy(x: scale, y: scale)
    }
}

struct AlmenaLight: Shape {
    static let cursor = CGPath(roundedRect: CGRect(x: 51, y: 66, width: 25, height: 11), cornerWidth: 4, cornerHeight: 4, transform: nil)
    func path(in rect: CGRect) -> Path { Path(Self.cursor).applying(AlmenaWall.fit(rect)) }
}

struct AlmenaMark: View {
    let color: Color
    var lit = false
    /// The light keeps its color in every theme, like the icon.
    private let signal = Color(red: 1, green: 0.71, blue: 0.28)
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            AlmenaWall().fill(color, style: FillStyle(eoFill: true))
            AlmenaLight().fill(lit ? signal : color.opacity(0.28))
                .shadow(color: lit ? signal.opacity(0.7) : .clear, radius: 3)
        }
        .animation(still ? nil : .easeOut(duration: 0.25), value: lit)
        .accessibilityHidden(true)
    }
}

import AppKit
import SwiftUI

/// Changes the size of the panel next to it. A double click brings back the usual one.
struct PanelDivider: View {
    /// Where the panel is, seen from the line.
    enum Side { case left, right, below }
    @Binding var size: Double
    let usual: Double
    let limits: ClosedRange<Double>
    var side = Side.left
    @State private var start: Double?
    @State private var hovered = false

    static func fit(_ size: Double, _ limits: ClosedRange<Double>) -> Double { min(limits.upperBound, max(limits.lowerBound, size)) }

    /// A window can be too small for what was chosen. What was chosen is kept for when it fits again.
    static func limits(_ least: Double, _ most: Double) -> ClosedRange<Double> { least...max(least, most) }

    var body: some View {
        let flat = side == .below
        Rectangle().fill(hovered || start != nil ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator))
            .frame(width: flat ? nil : 1, height: flat ? 1 : nil)
            .frame(width: flat ? nil : 9, height: flat ? 9 : nil).contentShape(Rectangle())
            .onHover { over in
                guard over != hovered else { return }
                hovered = over
                if over { (flat ? NSCursor.resizeUpDown : .resizeLeftRight).push() } else { NSCursor.pop() }
            }
            .onDisappear { if hovered { NSCursor.pop() } }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { value in
                let from = start ?? Self.fit(size, limits)
                start = from
                let move = flat ? -value.translation.height : side == .left ? value.translation.width : -value.translation.width
                size = Self.fit(from + move, limits)
            }.onEnded { _ in start = nil })
            .onTapGesture(count: 2) { size = usual }
            .frame(width: flat ? nil : 1, height: flat ? 1 : nil).zIndex(1)
            .accessibilityElement().accessibilityLabel(L("Size of the panel")).accessibilityValue(String(Int(Self.fit(size, limits))))
            .accessibilityAdjustableAction { size = Self.fit(Self.fit(size, limits) + ($0 == .increment ? 40 : -40), limits) }
            .help(L("Drag to change the size. Double click for the usual one."))
    }
}

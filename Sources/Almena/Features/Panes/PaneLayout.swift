import Foundation

/// Which sessions share the window. Only geometry lives here, so terminals keep their
/// views, and their processes, when the layout changes.
indirect enum PaneLayout: Codable, Equatable {
    enum Axis: String, Codable { case horizontal, vertical }
    case leaf(UUID)
    case split(id: UUID, axis: Axis, ratio: Double, first: PaneLayout, second: PaneLayout)

    struct Divider: Identifiable, Equatable {
        let id: UUID
        let axis: Axis
        let frame: CGRect
        let area: CGRect
    }
    static let gap: CGFloat = 9

    var sessions: [UUID] {
        switch self {
        case .leaf(let id): return [id]
        case .split(_, _, _, let first, let second): return first.sessions + second.sessions
        }
    }

    func replacing(_ old: UUID, with new: UUID) -> PaneLayout {
        switch self {
        case .leaf(let id): return .leaf(id == old ? new : id)
        case .split(let id, let axis, let ratio, let first, let second):
            return .split(id: id, axis: axis, ratio: ratio, first: first.replacing(old, with: new),
                          second: second.replacing(old, with: new))
        }
    }

    func splitting(_ target: UUID, axis: Axis, adding new: UUID) -> PaneLayout {
        switch self {
        case .leaf(let id):
            return id == target ? .split(id: UUID(), axis: axis, ratio: 0.5, first: self, second: .leaf(new)) : self
        case .split(let id, let own, let ratio, let first, let second):
            return .split(id: id, axis: own, ratio: ratio, first: first.splitting(target, axis: axis, adding: new),
                          second: second.splitting(target, axis: axis, adding: new))
        }
    }

    func removing(_ target: UUID) -> PaneLayout? {
        switch self {
        case .leaf(let id): return id == target ? nil : self
        case .split(let id, let axis, let ratio, let first, let second):
            guard let a = first.removing(target) else { return second.removing(target) }
            guard let b = second.removing(target) else { return a }
            return .split(id: id, axis: axis, ratio: ratio, first: a, second: b)
        }
    }

    func resizing(_ target: UUID, to value: Double) -> PaneLayout {
        guard case .split(let id, let axis, let ratio, let first, let second) = self else { return self }
        return .split(id: id, axis: axis, ratio: id == target ? min(0.85, max(0.15, value)) : ratio,
                      first: first.resizing(target, to: value), second: second.resizing(target, to: value))
    }

    func frames(in area: CGRect) -> (panes: [UUID: CGRect], dividers: [Divider]) {
        switch self {
        case .leaf(let id): return ([id: area], [])
        case .split(let id, let axis, let ratio, let first, let second):
            var a = area, b = area, bar = area
            if axis == .horizontal {
                a.size.width = max(0, (area.width - Self.gap) * ratio)
                bar.origin.x = a.maxX
                bar.size.width = Self.gap
                b.origin.x = bar.maxX
                b.size.width = max(0, area.maxX - bar.maxX)
            } else {
                a.size.height = max(0, (area.height - Self.gap) * ratio)
                bar.origin.y = a.maxY
                bar.size.height = Self.gap
                b.origin.y = bar.maxY
                b.size.height = max(0, area.maxY - bar.maxY)
            }
            let one = first.frames(in: a), two = second.frames(in: b)
            return (one.panes.merging(two.panes) { left, _ in left },
                    [Divider(id: id, axis: axis, frame: bar, area: area)] + one.dividers + two.dividers)
        }
    }
}

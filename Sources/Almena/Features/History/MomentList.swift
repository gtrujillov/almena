import SwiftUI

/// Your messages, newest first. Each one shows what it changed and is a place to return to.
/// Which changes are on screen.
enum ReviewScope: Equatable {
    case start, uncommitted, moment(Moment)
    var moment: Moment? { if case .moment(let moment) = self { return moment } else { return nil } }
    var title: String {
        switch self {
        case .start: return L("Since the task began")
        case .uncommitted: return L("Not committed")
        case .moment: return L("One message")
        }
    }
}

struct MomentList: View {
    let history: History
    @Binding var chosen: ReviewScope
    let close: () -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach([ReviewScope.start, .uncommitted], id: \.title) { scope in
                    row(scope.title, detail: "", symbol: scope == .start ? "flag" : "square.stack.3d.up", selected: chosen == scope) { chosen = scope }
                }
                if !history.moments.isEmpty { Divider().padding(.vertical, 4) }
                ForEach(history.moments.reversed()) { moment in
                    row(moment.label, detail: moment.date.formatted(Date.FormatStyle(date: Calendar.current.isDateInToday(moment.date) ? .omitted : .abbreviated, time: .shortened, locale: Localizer.shared.locale)),
                        symbol: moment.returned ? "arrow.uturn.backward.circle" : "circle", selected: chosen.moment == moment) { chosen = .moment(moment) }
                }
            }.padding(8)
        }
        .frame(width: 360).frame(maxHeight: 380).fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ title: String, detail: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button { action(); close() } label: {
            HStack(spacing: 9) {
                Image(systemName: selected ? "checkmark.circle.fill" : symbol).foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).frame(width: 18)
                Text(title).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 10)
                Text(detail).font(.callout).foregroundStyle(.secondary).monospacedDigit().fixedSize()
            }
            .padding(.horizontal, 8).padding(.vertical, 7).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

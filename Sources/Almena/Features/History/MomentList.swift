import SwiftUI

/// Your messages, newest first. Each one shows what it changed and is a place to return to.
struct MomentList: View {
    let history: History
    @Binding var chosen: Moment?
    let close: () -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                row(L("All changes"), detail: "", symbol: "square.stack.3d.up", selected: chosen == nil) { chosen = nil }
                Divider().padding(.vertical, 4)
                ForEach(history.moments.reversed()) { moment in
                    row(moment.label, detail: moment.date.formatted(Date.FormatStyle(date: Calendar.current.isDateInToday(moment.date) ? .omitted : .abbreviated, time: .shortened, locale: Localizer.shared.locale)),
                        symbol: moment.returned ? "arrow.uturn.backward.circle" : "circle", selected: chosen == moment) { chosen = moment }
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

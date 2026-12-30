import SwiftUI

/// The way of the agent, as a listing. A file that changed leads to its changes, and the others open.
struct RouteSection: View {
    let route: Route
    let palette: Palette
    let open: (Route.Stop) -> Void
    @AppStorage("route") private var shown = true
    @State private var whole = false
    private static let most = 12

    private var summary: String {
        [(L("Searches: {0}", String(route.count(.search))), route.count(.search)),
         (L("Looked at: {0}", String(route.count(.look))), route.count(.look)),
         (L("Changed: {0}", String(route.count(.change))), route.count(.change))].filter { $0.1 > 0 }.map(\.0).joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { shown.toggle() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).rotationEffect(.degrees(shown ? 90 : 0)).foregroundStyle(.secondary)
                    Text(L("The way here")).fontWeight(.medium)
                    Spacer(minLength: 4)
                    Text(summary).foregroundStyle(.secondary).monospacedDigit()
                }
                .font(.callout).lineLimit(1).padding(.horizontal, 14).frame(height: 34).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(L("What the agent says it has done, in order. A command can read other files without saying so."))
            .accessibilityValue(summary)
            if shown {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(whole ? route.stops : Array(route.stops.prefix(Self.most))) { row($0) }
                    if route.stops.count > Self.most {
                        Button(whole ? L("Show fewer") : L("{0} more", String(route.stops.count - Self.most))) { whole.toggle() }
                            .buttonStyle(.plain).font(.callout).foregroundStyle(palette.tint).padding(.leading, 36).padding(.vertical, 5)
                    }
                }.padding(.bottom, 8)
            }
        }
    }

    @ViewBuilder private func row(_ stop: Route.Stop) -> some View {
        let changed = stop.kind == .change
        let content = HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: Self.symbol(stop.kind)).font(.system(size: 10, weight: changed ? .bold : .regular))
                .foregroundStyle(changed ? AnyShapeStyle(palette.tint) : AnyShapeStyle(.secondary)).frame(width: 14)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: stop.kind == .search ? "“\(stop.name)”" : stop.name).truncationMode(.head).lineLimit(1)
                    .foregroundStyle(changed ? AnyShapeStyle(palette.text) : AnyShapeStyle(.secondary))
                if let said = stop.said {
                    Text(L("It said: “{0}”", said)).font(.caption).foregroundStyle(.secondary).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .font(.callout).padding(.leading, 14).padding(.trailing, 14).padding(.vertical, 3).contentShape(Rectangle())
        if stop.kind == .search { content.help(Self.title(stop.kind)).accessibilityElement(children: .combine).accessibilityLabel("\(Self.title(stop.kind)): \(stop.name)") }
        else {
            Button { open(stop) } label: { content }.buttonStyle(.plain).help("\(Self.title(stop.kind)) · \(stop.name)")
                .accessibilityLabel("\(stop.name), \(Self.title(stop.kind))").accessibilityValue(stop.said ?? "")
        }
    }

    private static func symbol(_ kind: Visit.Kind) -> String {
        switch kind {
        case .search: return "magnifyingglass"
        case .look: return "eye"
        case .named: return "terminal"
        case .change: return "pencil"
        }
    }

    private static func title(_ kind: Visit.Kind) -> String {
        switch kind {
        case .search: return L("It searched for this")
        case .look: return L("It read it")
        case .named: return L("A command names it")
        case .change: return L("Changed")
        }
    }
}

/// One thought of the person, in their own words. It is saved while it is written.
struct ExplanationSection: View {
    @Binding var text: String
    let palette: Palette
    @State private var writing = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(L("In your words")).fontWeight(.medium).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                Text(L("Only on this Mac. The agent does not see it.")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }.font(.callout)
            WritingField(text: $text, label: L("In your words"), font: .systemFont(ofSize: 13), ink: NSColor(rgb: palette.ink),
                         accent: NSColor(rgb: palette.accent), focus: writing, maxLines: 6, submit: { NSApp.keyWindow?.makeFirstResponder(nil) }) { key in
                guard case .escape = key else { return false }
                NSApp.keyWindow?.makeFirstResponder(nil)
                return true
            }
            .overlay(alignment: .topLeading) {
                if text.isEmpty { Text(L("What was happening, and why is this the solution?")).foregroundStyle(.tertiary).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true) }
            }
        }.padding(.horizontal, 14).padding(.vertical, 9)
    }
}

/// What you wrote about a file another time.
struct PastExplanations: View {
    let items: [Explanation]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(items.prefix(3)) { item in
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: "text.bubble").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
                    (Text(verbatim: item.text) + Text(verbatim: "  \(item.date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Localizer.shared.locale)))").foregroundStyle(.secondary))
                        .font(.callout).lineLimit(4).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
                .accessibilityElement(children: .combine).accessibilityLabel(L("You wrote: “{0}”", item.text))
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 8)
    }
}

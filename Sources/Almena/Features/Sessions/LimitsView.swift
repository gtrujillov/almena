import SwiftUI

/// What is left of the plan, at the bottom of the sidebar.
struct LimitsView: View {
    let limits: UsageLimits
    let palette: Palette

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(spacing: 6) {
                if let short = limits.short, short.renews > context.date { row(L("5 hours"), short, soon: true) }
                if let week = limits.week, week.renews > context.date { row(L("Week"), week, soon: false) }
            }
        }
    }

    private func row(_ name: String, _ window: UsageLimits.Window, soon: Bool) -> some View {
        let used = min(1, max(0, window.used / 100)), full = window.used >= 90
        let when = window.renews.formatted(soon ? .dateTime.hour().minute().locale(Localizer.shared.locale) : .dateTime.weekday(.abbreviated).hour().minute().locale(Localizer.shared.locale))
        return VStack(spacing: 3) {
            HStack {
                Text(name)
                Spacer()
                Text(verbatim: "\(Int(window.used.rounded())) %").monospacedDigit().foregroundStyle(full ? AnyShapeStyle(palette.removed) : AnyShapeStyle(.secondary))
                Text(verbatim: "↻ \(when)").monospacedDigit()
            }.font(.caption).foregroundStyle(.secondary)
            GeometryReader { area in
                Capsule().fill(.primary.opacity(0.09))
                Capsule().fill(full ? palette.removed : palette.tint).frame(width: max(3, area.size.width * used))
            }.frame(height: 3)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Claude Code, \(name)").accessibilityValue(L("{0}% used. Renews: {1}", String(Int(window.used.rounded())), when))
        .help(L("Claude Code · {0}% used. Renews: {1}", String(Int(window.used.rounded())), when))
    }
}

/// Offers to go on by itself when the limit renews. It is a decision of the user each time, because it uses their plan.
struct ContinueLater: View {
    let session: Session
    let palette: Palette

    var body: some View {
        if let date = session.resumes {
            HStack(spacing: 10) {
                Text(L("Continues at {0}, if Almena is open", ContinueLater.text(date))).foregroundStyle(palette.tint)
                Button(L("Cancel")) { session.continueLater(false) }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
        } else if let date = session.renewal {
            Button("→ \(L("Continue when it renews, at {0}", ContinueLater.text(date)))") { session.continueLater(true) }
                .buttonStyle(.plain).foregroundStyle(palette.tint)
                .help(L("Almena will ask the agent to go on. It uses your plan, as if you asked for it."))
        }
    }

    static func text(_ date: Date) -> String {
        date.formatted(Calendar.current.isDateInToday(date) ? .dateTime.hour().minute().locale(Localizer.shared.locale) : .dateTime.weekday(.abbreviated).hour().minute().locale(Localizer.shared.locale))
    }
}

import SwiftUI

/// The whole project by its parts, and which ones are no longer as you last saw them.
struct ProjectMap: View {
    let session: Session
    let work: Workspace
    let style: TerminalStyle
    @State private var part: String?
    @State private var chosen: Survey.Function?
    /// What you look at now stays in the list, so it does not move while you read.
    @State private var kept: Set<String> = []
    @State private var code: [CodeRow] = []
    @AppStorage("flowDetailWidth") private var detailWidth = 420.0

    private var palette: Palette { style.palette }
    private var knowledge: Knowledge { work.knowledge(of: session) }

    private func refresh() async {
        await session.flow.look(session.history.snapshots)
        await knowledge.refresh()
    }

    var body: some View {
        Group {
            if let survey = session.flow.survey {
                let waiting = survey.functions.values.filter { knowledge.waits($0) }.sorted { ($0.path, $0.line) < ($1.path, $1.line) }
                GeometryReader { proxy in
                    HStack(spacing: 0) {
                        map(survey, waiting)
                        if let chosen, proxy.size.width > 640 {
                            let sides = PanelDivider.limits(260, proxy.size.width * 0.7)
                            PanelDivider(size: $detailWidth, usual: 420, limits: sides, side: .right)
                            detail(chosen).frame(width: PanelDivider.fit(detailWidth, sides))
                        }
                    }
                }
            } else {
                ContentUnavailableView(session.flow.surveyIssue == nil ? L("Reading the code…") : L("The project could not be read"), systemImage: "square.grid.2x2",
                                       description: Text(session.flow.surveyIssue ?? "")).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: work.pulse + work.disk) {
            if session.flow.survey != nil { try? await Task.sleep(for: .milliseconds(700)) }
            if !Task.isCancelled { await refresh() }
        }
        .task(id: chosen) {
            guard let chosen else { code = []; return }
            let next = await session.flow.code(of: chosen, session.history.snapshots)
            guard !Task.isCancelled else { return }
            code = next
            guard !next.isEmpty, await Attentive.wait() else { return }
            kept.insert(chosen.id)
            knowledge.look(chosen.id, print: chosen.print)
        }
    }

    private func map(_ survey: Survey, _ waiting: [Survey.Function]) -> some View {
        let count = Dictionary(grouping: waiting, by: \.path).mapValues(\.count)
        let files = part.flatMap { part in survey.layers.flatMap { layer in layer.pieces.filter { Self.id(layer, $0) == part } }.first?.files }.map(Set.init)
        let listed = survey.functions.values.filter { knowledge.waits($0) || kept.contains($0.id) }.filter { files?.contains($0.path) ?? true }.sorted { ($0.path, $0.line) < ($1.path, $1.line) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(waiting.isEmpty ? L("Nothing has changed since you last looked") : L("No longer as you last saw it: {0}", String(waiting.count)))
                        .font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Text(L("It counts the functions that changed with an agent in Almena and the ones that you have looked at here. It knows nothing about the rest.")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(survey.layers) { layer in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: layer.pattern?.name ?? (survey.layers.count == 1 ? L("Parts") : L("Other parts"))).font(.headline).foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], alignment: .leading, spacing: 10) {
                            ForEach(layer.pieces.filter { !$0.files.isEmpty }) { piece in card(piece, Self.id(layer, piece), piece.files.reduce(0) { $0 + (count[$1] ?? 0) }) }
                        }
                    }
                }
                if !survey.unknown.isEmpty {
                    Text(L("Part not known: {0}", String(survey.unknown.count))).foregroundStyle(.secondary).help(survey.unknown.prefix(20).joined(separator: "\n"))
                }
                if !listed.isEmpty {
                    LazyVStack(alignment: .leading, spacing: 0) { ForEach(listed) { row($0) } }
                }
            }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private static func id(_ layer: Architecture.Layer, _ piece: Architecture.Layer.Piece) -> String { layer.id + "\n" + piece.seat.letter + "\n" + piece.seat.part.rawValue }

    private func card(_ piece: Architecture.Layer.Piece, _ id: String, _ waiting: Int) -> some View {
        let color = waiting > 0 ? palette.signal : Color.secondary.opacity(0.35)
        return Button { part = part == id ? nil : id } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if !piece.seat.letter.isEmpty { Text(verbatim: piece.seat.letter).fontWeight(.bold).foregroundStyle(waiting > 0 ? palette.signal : .secondary) }
                    Text(verbatim: piece.seat.part.name).fontWeight(.semibold)
                }
                Text(waiting > 0 ? L("Not looked at yet: {0}", String(waiting)) : L("Files: {0}", String(piece.files.count)))
                    .font(.callout).foregroundStyle(waiting > 0 ? AnyShapeStyle(palette.signal) : AnyShapeStyle(.secondary))
            }
            .lineLimit(1).padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(part == id ? palette.tint.opacity(0.2) : palette.sidebar, in: RoundedRectangle(cornerRadius: 11))
            // A broken line, as in a map, is what you do not know for sure.
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(color, style: StrokeStyle(lineWidth: waiting > 0 ? 2 : 1, dash: waiting > 0 ? [6, 4] : [])))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help(piece.seat.part.purpose).accessibilityAddTraits(part == id ? .isSelected : [])
    }

    private func row(_ function: Survey.Function) -> some View {
        let waits = knowledge.waits(function)
        return Button { chosen = function } label: {
            HStack(spacing: 10) {
                Text(verbatim: waits ? "◆" : "✓").foregroundStyle(waits ? palette.signal : palette.added).accessibilityHidden(true)
                Text(verbatim: function.title).font(.system(.body, design: .monospaced))
                Spacer(minLength: 8)
                Text(verbatim: function.path).font(.callout).foregroundStyle(.secondary).truncationMode(.head)
            }
            .lineLimit(1).padding(.horizontal, 10).padding(.vertical, 7)
            .background(chosen?.id == function.id ? palette.tint.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityValue(waits ? L("Not looked at yet") : L("You have looked at it"))
    }

    private func detail(_ function: Survey.Function) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: function.title).font(.system(.title3, design: .monospaced).weight(.semibold)).textSelection(.enabled)
                Button { work.open(knowledge.url(function.path)) } label: { Text(verbatim: "\(function.path):\(function.line)").truncationMode(.head).lineLimit(1) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help(function.path)
                if !code.isEmpty {
                    CodeRows(rows: Array(code.prefix(400)), path: function.path, style: style).equatable()
                        .padding(.vertical, 8).background(palette.canvas, in: RoundedRectangle(cornerRadius: 8))
                }
                let words = knowledge.explanations(of: function.path)
                if !words.isEmpty {
                    Text(L("You wrote another time")).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(words.prefix(2)) { Text(verbatim: $0.text).fixedSize(horizontal: false, vertical: true) }
                }
            }.font(.callout).frame(maxWidth: .infinity, alignment: .leading).padding(18)
        }.background(palette.sidebar)
    }
}

/// Something only counts as looked at when it has been in front of you for a moment, with Almena in use.
@MainActor enum Attentive {
    static var active = { NSApp?.isActive == true }

    static func wait() async -> Bool {
        var left = 4
        while left > 0 {
            try? await Task.sleep(for: .milliseconds(500))
            if Task.isCancelled { return false }
            if active() { left -= 1 }
        }
        return true
    }
}

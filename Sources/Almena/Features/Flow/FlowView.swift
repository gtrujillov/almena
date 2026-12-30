import SwiftUI

/// The flow of the change, drawn from the code. It walks through it as a person would: where it begins, how it gets there,
/// what is not involved, what has changed and where it can be noticed.
struct FlowView: View {
    let session: Session
    let work: Workspace
    let style: TerminalStyle
    @State private var place = 0
    @State private var stage = Flow.Stage.understand
    @State private var past = false
    @State private var chosen: String?
    @Environment(\.accessibilityReduceMotion) private var still
    @FocusState private var focused: Bool

    private var palette: Palette { style.palette }
    private var reader: FlowReader { session.flow }
    private var flows: [Flow] { reader.chart.flows }
    private var flow: Flow? { flows.indices.contains(place) ? flows[place] : flows.first }

    private func refresh() async {
        await session.examine()
        guard !Task.isCancelled else { return }
        await work.knowledge(of: session).load()
        await reader.refresh(session.examiner, session.history.snapshots)
        if let chosen, flow?.node(chosen) == nil { self.chosen = nil }
        if chosen == nil { chosen = flow?.focus }
    }

    private func go(_ next: Flow.Stage) {
        withAnimation(still ? nil : .easeInOut(duration: 0.35)) {
            stage = next
            // Until the change is understood, what you see is how it was.
            past = next.rawValue < Flow.Stage.understand.rawValue
            if next == .understand || next == .reach { chosen = flow?.focus }
        }
    }

    private func step(_ move: Int) {
        guard let stages = flow?.stages, let index = stages.firstIndex(of: stage), stages.indices.contains(index + move) else { return }
        go(stages[index + move])
    }

    var body: some View {
        VStack(spacing: 0) {
            if session.activity.blocks { waiting; Divider() }
            if let flow {
                GeometryReader { proxy in
                    let wide = proxy.size.width > 860
                    HStack(spacing: 0) {
                        VStack(spacing: 0) {
                            heading(flow)
                            FlowCanvas(flow: flow, lit: flow.lit(stage, about: chosen), stage: stage, past: past, chosen: $chosen, palette: palette)
                            if !wide, let chosen, let node = flow.node(chosen) { Divider(); detail(flow, node).frame(height: min(230, proxy.size.height * 0.38)) }
                        }
                        if wide, let node = flow.node(chosen ?? flow.focus) { Divider(); detail(flow, node).frame(width: 330) }
                    }
                }
                Divider()
                steps(flow)
            } else { empty }
        }
        .background(palette.canvas)
        .focusable().focusEffectDisabled().focused($focused)
        .onKeyPress(.rightArrow) { step(1); return .handled }
        .onKeyPress(.leftArrow) { step(-1); return .handled }
        .onAppear { focused = true }
        .task(id: work.pulse + work.disk) {
            // An agent changes many files in a row.
            if reader.state != .pending { try? await Task.sleep(for: .milliseconds(700)) }
            if !Task.isCancelled { await refresh() }
        }
    }

    // MARK: Around the drawing

    private var waiting: some View {
        HStack(spacing: 10) {
            Label(session.reason.isEmpty ? session.headline : session.reason, systemImage: session.symbol).foregroundStyle(palette.signal).lineLimit(1)
            Spacer(minLength: 4)
            Button(L("Answer")) { session.flowing = false; work.focusCurrent() }.buttonStyle(.borderedProminent)
        }.padding(.horizontal, 20).padding(.vertical, 8)
    }

    private var empty: some View {
        let loading = reader.state == .pending
        var reason: String?
        if case .failed(let message) = reader.state { reason = message }
        return VStack(spacing: 18) {
            ContentUnavailableView(loading ? L("Reading the code…") : reason != nil ? L("The flow could not be drawn") : L("There is no flow to draw yet"),
                                   systemImage: Command.flow.symbol,
                                   description: Text(loading ? "" : reason ?? L("When a Swift function changes, you will see here who calls it and what it calls. It is read from the code on this Mac and does not use tokens.")))
            if !loading { others }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var others: some View {
        if !reader.chart.others.isEmpty {
            Button(L("Changed files that are not in the drawing: {0}", String(reader.chart.others.count))) { work.reviewing = true }
                .buttonStyle(.plain).font(.callout).foregroundStyle(.secondary).help(reader.chart.others.prefix(20).joined(separator: "\n"))
        }
    }

    private func heading(_ flow: Flow) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title(flow)).font(.title2.weight(.semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text(caption(flow)).font(.body).foregroundStyle(.secondary).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if flows.count > 1 {
                Menu {
                    ForEach(Array(flows.enumerated()), id: \.offset) { index, item in
                        Button(item.node(item.focus)?.title ?? "") { place = index; chosen = item.focus }
                    }
                } label: { Text(L("Flow {0} of {1}", String(min(place, flows.count - 1) + 1), String(flows.count))) }
                    .menuStyle(.borderlessButton).fixedSize()
            }
            Picker(L("Moment"), selection: $past.animation(still ? nil : .easeInOut(duration: 0.35))) {
                Text(L("Before")).tag(true)
                Text(L("After")).tag(false)
            }.pickerStyle(.segmented).labelsHidden().fixedSize()
        }.padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 6)
    }

    private func names(_ list: [String], _ most: Int = 3) -> String {
        let shown = list.prefix(most).joined(separator: ", ")
        return list.count > most ? L("{0} and {1} more", shown, String(list.count - most)) : shown
    }

    private func title(_ flow: Flow) -> String {
        let node = flow.node(chosen ?? flow.focus) ?? flow.node(flow.focus)
        switch stage {
        case .locate: return L("It begins in {0}", names(titles(flow, flow.lit(.locate)), 2))
        case .trace: return L("This is how it gets to the change")
        case .narrow: return L("Near it, and without changes")
        case .understand:
            guard let node else { return "" }
            switch node.role {
            case .added: return L("{0} is new", node.title)
            case .removed: return L("{0} is gone", node.title)
            case .changed: return L("{0} has changed", node.title)
            case .way, .near: return L("{0} has not changed", node.title)
            }
        case .reach: return flow.reach.isEmpty ? L("Nothing else in the project uses it") : L("It can be noticed in {0}", names(flow.reach, 2))
        }
    }

    private func titles(_ flow: Flow, _ ids: Set<String>) -> [String] { flow.nodes.filter { ids.contains($0.id) }.map(\.title) }

    private func caption(_ flow: Flow) -> String {
        switch stage {
        case .locate: return L("Nothing in this drawing comes before.")
        case .trace: return L("Each arrow is a call: what is on the left uses what is on the right.")
        case .narrow: return L("What changed uses {0}, and that code is the same as before.", names(titles(flow, flow.lit(.narrow))))
        case .understand:
            let node = flow.node(chosen ?? flow.focus) ?? flow.node(flow.focus), news = flow.news(of: node?.id ?? "")
            var parts: [String] = []
            if node?.role == .changed, !news.gone.isEmpty { parts.append(L("It no longer calls {0}.", names(news.gone))) }
            if node?.role == .changed, !news.new.isEmpty { parts.append(L("Now it calls {0}.", names(news.new))) }
            if parts.isEmpty, node?.role == .changed { parts.append(L("It changes inside, and what is drawn around it stays the same.")) }
            if flow.hidden > 0 { parts.append(L("{0} more changes of this flow do not fit.", String(flow.hidden))) }
            return parts.joined(separator: " ")
        case .reach:
            let tests = flow.nodes.filter(\.different).map(\.tests).reduce(0, +)
            let all = flow.reach.count > 2 ? L("In all: {0}.", names(flow.reach, 12)) + " " : ""
            return all + (tests == 0 ? L("No test calls these changes directly.") : L("Tests that call these changes directly: {0}.", String(tests)))
        }
    }

    private func steps(_ flow: Flow) -> some View {
        let stages = flow.stages, index = stages.firstIndex(of: stage) ?? 0
        return HStack(spacing: 4) {
            Button { step(-1) } label: { Image(systemName: "chevron.left").frame(width: 22, height: 18) }.disabled(index == 0).accessibilityLabel(L("Back"))
            Spacer(minLength: 4)
            ForEach(stages, id: \.self) { item in
                Button { go(item) } label: {
                    Text(Self.name(item)).fontWeight(item == stage ? .semibold : .regular)
                        .foregroundStyle(item == stage ? AnyShapeStyle(palette.text) : AnyShapeStyle(.secondary))
                        .padding(.horizontal, 11).padding(.vertical, 5)
                        .background(item == stage ? palette.tint.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(item == stage ? .isSelected : [])
            }
            Spacer(minLength: 4)
            Button { step(1) } label: { Image(systemName: "chevron.right").frame(width: 22, height: 18) }.disabled(index == stages.count - 1).accessibilityLabel(L("Continue"))
        }.lineLimit(1).padding(.horizontal, 16).padding(.vertical, 8)
    }

    private static func name(_ stage: Flow.Stage) -> String {
        switch stage {
        case .locate: return L("Locate")
        case .trace: return L("Trace")
        case .narrow: return L("Narrow down")
        case .understand: return L("Understand")
        case .reach: return L("Reach")
        }
    }

    // MARK: One function

    private func detail(_ flow: Flow, _ node: Flow.Node) -> some View {
        let knowledge = work.knowledge(of: session), now = flow.edges.filter { past ? $0.state != .added : $0.state != .removed }
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: node.title).font(.system(.title3, design: .monospaced).weight(.semibold)).textSelection(.enabled)
                    Button { work.open(knowledge.url(node.path)) } label: { Text(verbatim: "\(node.path):\(node.line)").truncationMode(.head).lineLimit(1) }
                        .buttonStyle(.plain).font(.callout).foregroundStyle(.secondary).disabled(node.role == .removed).help(node.path)
                }
                let lines = code(node)
                if !lines.isEmpty { block(L("What changed")) { FlowCode(lines: lines, palette: palette) } }
                if node.different, let said = said(node.path, knowledge) { block(L("Before changing this file, the agent said")) { Text(L("“{0}”", said)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) } }
                let words = knowledge.explanations(of: node.path).filter { $0.id != session.id }
                if !words.isEmpty { block(L("You wrote another time")) { ForEach(words.prefix(2)) { Text(verbatim: $0.text).fixedSize(horizontal: false, vertical: true) } } }
                relatives(L("Who uses it"), now.filter { $0.to == node.id }.map { ($0.from, $0.possible) }, flow)
                relatives(L("What it uses"), now.filter { $0.from == node.id }.map { ($0.to, $0.possible) }, flow)
                if node.tests > 0 { Label(L("Tests that call it: {0}", String(node.tests)), systemImage: "checkmark.seal").foregroundStyle(.secondary) }
                if reader.partial { Text(L("Part of the code could not be read, so something can be missing.")).font(.caption).foregroundStyle(.secondary) }
                others
            }.font(.callout).frame(maxWidth: .infinity, alignment: .leading).padding(18)
        }.background(palette.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                ExplanationSection(text: Binding(get: { knowledge.explanation(session.id)?.text ?? "" },
                                                 set: { knowledge.explain(session.id, $0, files: session.examiner.changes.map(\.path)) }), palette: palette)
            }.background(palette.sidebar)
        }
    }

    private func block(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    @ViewBuilder private func relatives(_ title: String, _ items: [(id: String, possible: Bool)], _ flow: Flow) -> some View {
        if !items.isEmpty {
            block(title) {
                ForEach(items, id: \.id) { item in
                    Button { chosen = item.id } label: {
                        Text(verbatim: flow.node(item.id)?.title ?? "").font(.system(.callout, design: .monospaced)).foregroundStyle(palette.tint)
                        + Text(verbatim: item.possible ? "  \(L("Possible"))" : "").foregroundStyle(.secondary)
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    /// The lines of the review that are inside this function.
    private func code(_ node: Flow.Node) -> [FileChange.Line] {
        guard node.different, let change = session.examiner.changes.first(where: { $0.path == node.path || $0.previous == node.path }) else { return [] }
        var inside = false
        return Array(change.lines.filter { line in
            if node.role == .removed { return line.kind == .removed && (node.line...node.end).contains(line.old ?? 0) }
            // A removed line goes with the ones around it.
            if let new = line.new { inside = (node.line...node.end).contains(new) }
            return inside && (line.kind == .added || line.kind == .removed)
        }.prefix(60))
    }

    private func said(_ path: String, _ knowledge: Knowledge) -> String? {
        session.trail.visits.last { $0.kind == .change && $0.said != nil && knowledge.place($0.place) == path }?.said
    }
}

private struct FlowCode: View {
    let lines: [FileChange.Line]
    let palette: Palette

    var body: some View {
        // The space that they all have in front says nothing here.
        let margin = lines.filter { !$0.text.allSatisfy(\.isWhitespace) }.map { $0.text.prefix(while: \.isWhitespace).count }.min() ?? 0
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(lines) { line in
                    Text(verbatim: (line.kind == .added ? "+ " : "− ") + line.text.dropFirst(margin)).foregroundStyle(line.kind == .added ? palette.added : palette.removed).padding(.vertical, 1.5)
                }
            }.font(.system(size: 12, design: .monospaced)).padding(10).textSelection(.enabled)
        }.background(palette.canvas, in: RoundedRectangle(cornerRadius: 8))
    }
}

/// The boxes and their arrows. If they do not fit, first they get smaller, and then it goes to what matters.
private struct FlowCanvas: View {
    let flow: Flow
    let lit: Set<String>
    let stage: Flow.Stage
    let past: Bool
    @Binding var chosen: String?
    let palette: Palette
    /// Something goes through the flow once, as a call would.
    @State private var progress = 0.0
    @Environment(\.accessibilityReduceMotion) private var still

    static let box = CGSize(width: 196, height: 58), gap = CGSize(width: 54, height: 44), margin: CGFloat = 26

    /// Each column is in the middle, so the drawing opens to both sides.
    private func center(_ column: Int, _ row: Int, _ seats: [Int: Int], _ size: CGSize) -> CGPoint {
        let height = CGFloat(seats[column] ?? 1) * (Self.box.height + Self.gap.height) - Self.gap.height
        return CGPoint(x: Self.margin + CGFloat(column) * (Self.box.width + Self.gap.width) + Self.box.width / 2,
                       y: (size.height - height) / 2 + CGFloat(row) * (Self.box.height + Self.gap.height) + Self.box.height / 2)
    }

    /// What must be on the screen in each moment.
    private var target: Int {
        let first = flow.nodes.filter { lit.contains($0.id) }.map(\.column).min(), focus = flow.node(chosen ?? flow.focus)?.column
        return (stage == .understand ? focus : first) ?? 0
    }

    var body: some View {
        let seats = flow.seats, columns = CGFloat((seats.keys.max() ?? 0) + 1), rows = CGFloat(seats.values.max() ?? 1)
        let size = CGSize(width: columns * (Self.box.width + Self.gap.width) - Self.gap.width + Self.margin * 2,
                          height: rows * (Self.box.height + Self.gap.height) - Self.gap.height + Self.margin * 2 + 20)
        GeometryReader { proxy in
            let scale = min(1.15, max(0.7, min(proxy.size.width / size.width, proxy.size.height / size.height)))
            let last = Double(max(1, columns - 1))
            ScrollViewReader { reader in
                ScrollView([.horizontal, .vertical]) {
                    ZStack(alignment: .topLeading) {
                        // The boxes are placed by hand, so the scroll needs something that really is in each column.
                        HStack(spacing: 0) { ForEach(0..<Int(columns), id: \.self) { column in Color.clear.id(column) } }.accessibilityHidden(true)
                        ForEach(flow.edges) { edge in arrow(edge, points(edge, seats, size), last) }
                        ForEach(flow.nodes) { node in box(node, scale).position(scaled(center(node.column, node.row, seats, size), scale)) }
                    }
                    .frame(width: size.width * scale, height: size.height * scale)
                    .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize, axes: [.horizontal, .vertical])
                .environment(\.flowScale, scale)
                .onAppear { reader.scrollTo(target, anchor: .center); run() }
                .onChange(of: flow.id) { reader.scrollTo(target, anchor: .center) }
                .onChange(of: stage) {
                    withAnimation(still ? nil : .easeInOut(duration: 0.35)) { reader.scrollTo(target, anchor: .center) }
                    run()
                }
                .onChange(of: past) { run() }
            }
        }
    }

    private func scaled(_ point: CGPoint, _ scale: CGFloat) -> CGPoint { CGPoint(x: point.x * scale, y: point.y * scale) }

    private func run() {
        guard !still else { return }
        progress = 0
        withAnimation(.linear(duration: 0.5 * Double(flow.seats.count)).delay(0.3)) { progress = 1 }
    }

    // MARK: Arrows

    private func points(_ edge: Flow.Edge, _ seats: [Int: Int], _ size: CGSize) -> [CGPoint] {
        guard let from = flow.node(edge.from), let to = flow.node(edge.to) else { return [] }
        return [center(from.column, from.row, seats, size)] + edge.bends.map { center($0.column, $0.row, seats, size) } + [center(to.column, to.row, seats, size)]
    }

    @ViewBuilder private func arrow(_ edge: Flow.Edge, _ points: [CGPoint], _ last: Double) -> some View {
        let absent = past ? edge.state == .added : edge.state == .removed
        if !absent, points.count > 1 {
            let on = lit.contains(edge.from) && lit.contains(edge.to)
            let color = edge.state == .added ? palette.added : edge.state == .removed ? palette.removed : on ? palette.tint : .secondary
            ArrowView(points: points, style: StrokeStyle(lineWidth: edge.state == .same ? 1.5 : 2.5, lineCap: .round, lineJoin: .round, dash: edge.possible ? [2, 6] : edge.state == .removed ? [7, 6] : []),
                      color: color, dot: on && !still, start: Double(flow.node(edge.from)?.column ?? 0) / last, end: Double(flow.node(edge.to)?.column ?? 0) / last, progress: progress)
                .opacity(on ? 1 : 0.22).accessibilityHidden(true).transition(.opacity)
        }
    }

    // MARK: Boxes

    private func label(_ node: Flow.Node) -> (text: String, color: Color)? {
        switch node.role {
        case .changed: return (L("Changed"), palette.signal)
        case .added: return (L("New"), palette.added)
        case .removed: return (L("Gone"), palette.removed)
        case .way, .near: return node.view ? (L("View"), .secondary) : node.entry ? (L("Beginning"), .secondary) : nil
        }
    }

    private func box(_ node: Flow.Node, _ scale: CGFloat) -> some View {
        let on = lit.contains(node.id), absent = past ? node.role == .added : node.role == .removed && stage != .understand
        let label = label(node), color = node.different ? label?.color ?? palette.tint : on ? palette.tint : Color.secondary.opacity(0.5)
        return Button { chosen = node.id } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: node.label.name).font(.system(size: max(11, 13 * scale), weight: .semibold, design: .monospaced)).strikethrough(node.role == .removed).truncationMode(.middle)
                Text(verbatim: node.label.owner).font(.system(size: max(10, 11 * scale))).foregroundStyle(.secondary)
            }
            .lineLimit(1).padding(.horizontal, 13 * scale).frame(width: Self.box.width * scale, height: Self.box.height * scale, alignment: .leading)
            .background(node.id == chosen ? palette.tint.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 11))
            .background(palette.sidebar, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(color, lineWidth: node.different ? 2 : 1.3))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topLeading) {
            if let label { Text(label.text).font(.system(size: 11, weight: .semibold)).foregroundStyle(label.color).fixedSize().offset(x: 3, y: -17) }
        }
        .opacity(absent ? 0.08 : on ? 1 : 0.4)
        .help("\(node.title)\n\(node.path):\(node.line)")
        .accessibilityLabel([node.title, label?.text ?? "", node.path].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityValue(flow.edges.filter { $0.from == node.id && $0.state != .removed }.compactMap { flow.node($0.to)?.title }.joined(separator: ", "))
        .accessibilityAddTraits(node.id == chosen ? .isSelected : [])
    }
}

private struct ScaleKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }
private extension EnvironmentValues { var flowScale: CGFloat { get { self[ScaleKey.self] } set { self[ScaleKey.self] = newValue } } }

private struct ArrowView: View {
    let points: [CGPoint], style: StrokeStyle, color: Color, dot: Bool, start: Double, end: Double
    let progress: Double
    @Environment(\.flowScale) private var scale

    var body: some View {
        let arrow = Arrow(points: points, box: FlowCanvas.box, scale: scale)
        ZStack(alignment: .topLeading) {
            arrow.stroke(color, style: style)
            arrow.head.stroke(color, style: StrokeStyle(lineWidth: style.lineWidth, lineCap: .round, lineJoin: .round))
            if dot { Dot(arrow: arrow, start: start, end: end, progress: progress).fill(color) }
        }
    }
}

private struct Arrow: Shape {
    let points: [CGPoint], box: CGSize, scale: CGFloat
    /// A call to something that is to its left goes back under the boxes.
    private var back: Bool { points.last!.x <= points[0].x }
    private var begin: CGPoint { CGPoint(x: points[0].x + (back ? 0 : box.width / 2), y: points[0].y + (back ? box.height / 2 : 0)) }
    private var end: CGPoint { CGPoint(x: points.last!.x - (back ? 0 : box.width / 2 + 3), y: points.last!.y + (back ? box.height / 2 + 3 : 0)) }

    func path(in rect: CGRect) -> Path {
        var path = Path(), last = begin
        path.move(to: last)
        func curve(to next: CGPoint) {
            let middle = (last.x + next.x) / 2
            path.addCurve(to: next, control1: CGPoint(x: middle, y: last.y), control2: CGPoint(x: middle, y: next.y))
            last = next
        }
        if back {
            let low = max(begin.y, end.y) + 34
            path.addCurve(to: end, control1: CGPoint(x: begin.x, y: low), control2: CGPoint(x: end.x, y: low))
        } else {
            for bend in points.dropFirst().dropLast() {
                curve(to: CGPoint(x: bend.x - box.width / 2, y: bend.y))
                last = CGPoint(x: bend.x + box.width / 2, y: bend.y)
                path.addLine(to: last)
            }
            curve(to: end)
        }
        return path.applying(CGAffineTransform(scaleX: scale, y: scale))
    }

    var head: Path {
        var path = Path()
        path.move(to: CGPoint(x: end.x + (back ? -5 : -7), y: end.y + (back ? 7 : -5)))
        path.addLine(to: end)
        path.addLine(to: CGPoint(x: end.x + (back ? 5 : -7), y: end.y + (back ? 7 : 5)))
        return path.applying(CGAffineTransform(scaleX: scale, y: scale))
    }
}

/// It is only seen while it crosses its own arrow.
private struct Dot: Shape {
    let arrow: Arrow, start: Double, end: Double
    var progress: Double
    var animatableData: Double { get { progress } set { progress = newValue } }

    func path(in rect: CGRect) -> Path {
        guard end > start, progress > start, progress < end, let point = arrow.path(in: rect).trimmedPath(from: 0, to: (progress - start) / (end - start)).currentPoint else { return Path() }
        return Path(ellipseIn: CGRect(x: point.x - 4.5, y: point.y - 4.5, width: 9, height: 9))
    }
}

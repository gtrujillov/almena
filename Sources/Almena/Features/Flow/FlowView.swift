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
    @State private var code: [CodeRow] = []
    @State private var project = false
    /// What you said, and the function that shows the answer.
    @State private var verdict: (about: String, text: String)?
    @AppStorage("flowDetailWidth") private var detailWidth = 420.0
    @AppStorage("flowDetailHeight") private var detailHeight = 280.0
    @Environment(\.accessibilityReduceMotion) private var still
    @FocusState private var focused: Bool

    private var palette: Palette { style.palette }
    private var reader: FlowReader { session.flow }
    private var flows: [Flow] { reader.chart.flows }
    private var flow: Flow? { flows.indices.contains(place) ? flows[place] : flows.first }

    private func refresh() async {
        await session.examine()
        guard !Task.isCancelled else { return }
        let knowledge = work.knowledge(of: session)
        await knowledge.load()
        await reader.refresh(session.examiner, session.history.snapshots)
        await knowledge.refresh()
        knowledge.meet(reader.chart.changes)
        if let chosen, flow?.node(chosen) == nil { self.chosen = nil }
        if chosen == nil { begin() }
    }

    /// It opens where there is something that you have not looked at.
    private func begin() {
        if reader.guessing {
            guard let first = flows.firstIndex(where: { $0.guessable }) else { reader.guessing = false; return begin() }
            place = first
            chosen = flow?.focus
            return
        }
        let waiting = Set(reader.chart.changes.filter { work.knowledge(of: session).waits($0) }.map(\.id))
        for (index, item) in flows.enumerated() {
            guard let node = waiting.contains(item.focus) ? item.focus : item.nodes.first(where: { waiting.contains($0.id) })?.id else { continue }
            place = index
            chosen = node
            return
        }
        chosen = flow?.focus
    }

    private func answer(_ id: String?) {
        guard let flow else { return }
        let node = id.flatMap(flow.node), right = node?.different == true, shown = right ? id! : flow.focus
        verdict = node.map { (shown, right ? L("Yes, it was there.") : L("You said {0}, and the change is here.", $0.title)) }
        withAnimation(still ? nil : .easeInOut(duration: 0.35)) {
            reader.guessing = false
            stage = .understand
            past = false
            chosen = shown
        }
    }

    private func change(_ node: Flow.Node) -> FunctionChange? { reader.chart.changes.first { $0.id == node.id } }

    private func go(_ next: Flow.Stage) {
        withAnimation(still ? nil : .easeInOut(duration: 0.35)) {
            stage = next
            // Until the change is understood, what you see is how it was.
            past = next.rawValue < Flow.Stage.understand.rawValue
            if next == .understand || next == .reach { chosen = flow?.focus }
        }
    }

    private func looked(_ flow: Flow) -> Set<String> {
        let knowledge = work.knowledge(of: session)
        return Set(reader.chart.changes.filter { !knowledge.waits($0) }.map(\.id))
    }

    private func step(_ move: Int) {
        guard !reader.guessing, !project else { return }
        guard let stages = flow?.stages, let index = stages.firstIndex(of: stage), stages.indices.contains(index + move) else { return }
        go(stages[index + move])
    }

    var body: some View {
        VStack(spacing: 0) {
            if session.activity.blocks { waiting; Divider() }
            if !reader.guessing {
                Picker(L("What is drawn"), selection: $project) {
                    Text(L("This change")).tag(false)
                    Text(L("The whole project")).tag(true)
                }.pickerStyle(.segmented).labelsHidden().fixedSize().frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.top, 14)
            }
            if project { ProjectMap(session: session, work: work, style: style) } else if let flow, reader.guessing {
                guess(flow)
            } else if let flow {
                GeometryReader { proxy in
                    let wide = proxy.size.width > 860
                    HStack(spacing: 0) {
                        let sides = PanelDivider.limits(260, proxy.size.width * 0.7), heights = PanelDivider.limits(120, proxy.size.height * 0.7)
                        VStack(spacing: 0) {
                            heading(flow)
                            layers(flow.node(chosen ?? flow.focus)?.place)
                            FlowCanvas(flow: flow, lit: flow.lit(stage, about: chosen), stage: stage, past: past, looked: looked(flow), chosen: $chosen, palette: palette, reader: reader)
                            if !wide, let node = flow.node(chosen ?? flow.focus) {
                                PanelDivider(size: $detailHeight, usual: 280, limits: heights, side: .below)
                                detail(flow, node).frame(height: PanelDivider.fit(detailHeight, heights))
                            }
                        }
                        if wide, let node = flow.node(chosen ?? flow.focus) {
                            PanelDivider(size: $detailWidth, usual: 420, limits: sides, side: .right)
                            detail(flow, node).frame(width: PanelDivider.fit(detailWidth, sides))
                        }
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
        .onKeyPress(characters: CharacterSet(charactersIn: "+-=0")) { press in
            if press.characters == "0" { reader.zoomToFit() } else { reader.zoom(by: press.characters == "-" ? 1 / 1.2 : 1.2) }
            return .handled
        }
        .onKeyPress(.escape) {
            guard reader.guessing else { return .ignored }
            answer(nil)
            return .handled
        }
        .onAppear { focused = true }
        .onDisappear { reader.guessing = false }
        .task(id: "\(flow?.node(chosen ?? flow?.focus ?? "").map { "\($0)" } ?? "") \(session.examiner.version ?? "")") {
            guard let flow, let node = flow.node(chosen ?? flow.focus) else { code = []; return }
            let next = await reader.code(of: node, session.examiner, session.history.snapshots)
            guard !Task.isCancelled else { return }
            code = next
        }
        .task(id: "\(reader.guessing) \(project) \(code.isEmpty) \(flow?.node(chosen ?? flow?.focus ?? "").flatMap(change).map { "\($0)" } ?? "")") {
            guard !reader.guessing, !project, !code.isEmpty, let node = flow?.node(chosen ?? flow?.focus ?? ""), let change = change(node), await Attentive.wait() else { return }
            work.knowledge(of: session).look(change.id, print: change.after)
        }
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

    /// The project as it was, without saying what has changed.
    private func guess(_ flow: Flow) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("Where do you think the change is?")).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Text(L("This is how it was before. Choose a function. Nobody keeps your answer.")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button(L("Show it to me")) { answer(nil) }.help("esc")
            }.padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 6)
            FlowCanvas(flow: flow, lit: Set(flow.nodes.map(\.id)), stage: .locate, past: true, guessing: true,
                       chosen: Binding(get: { nil }, set: { answer($0) }), palette: palette, reader: reader)
        }
    }

    private var empty: some View {
        let loading = reader.state == .pending
        var reason: String?
        if case .failed(let message) = reader.state { reason = message }
        return VStack(spacing: 18) {
            ContentUnavailableView(loading ? L("Reading the code…") : reason != nil ? L("The flow could not be drawn") : L("There is no flow to draw yet"),
                                   systemImage: Command.flow.symbol,
                                   description: Text(loading ? "" : reason ?? L("When a function changes, you will see here who calls it and what it calls. It is read from the code on this Mac and does not use tokens.")))
            if !loading { layers(nil).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 760); others }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private func layers(_ here: Architecture.Place?) -> some View {
        if !reader.chart.layers.isEmpty {
            LayersView(chart: reader.chart, here: here, palette: palette) { pattern, seat in
                // The first function of that piece, in this flow or in another one. If it cannot be drawn, its files are in the review.
                let order = [min(place, max(0, flows.count - 1))] + flows.indices
                for index in order where flows.indices.contains(index) {
                    guard let node = flows[index].nodes.first(where: { node in
                        node.different && node.place.map { $0.pattern == pattern && ($0.seat ?? Architecture.Seat("", $0.part)) == seat } == true
                    }) else { continue }
                    place = index
                    if stage != .understand { go(.understand) }
                    chosen = node.id
                    return
                }
                work.reviewing = true
            }
        }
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
            if let verdict, verdict.about == node?.id { parts.insert(verdict.text, at: 0) }
            else if parts.isEmpty, node?.role == .changed { parts.append(L("It changes inside, and what is drawn around it stays the same.")) }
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
                if let change = change(node) {
                    let waits = knowledge.waits(change)
                    Button { knowledge.look(change.id, print: waits ? change.after : change.before) } label: {
                        Label(waits ? L("Not looked at yet") : L("You have looked at it"), systemImage: waits ? "circle" : "checkmark.circle.fill").contentShape(Rectangle())
                    }.buttonStyle(.plain).foregroundStyle(waits ? palette.signal : .secondary)
                        .disabled(knowledge.states[node.path] == .reviewed).help(L("It is marked by itself after two seconds. Press it to change it."))
                }
                if let part = node.place {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: part.title).fontWeight(.semibold)
                        Text(part.part.purpose).fixedSize(horizontal: false, vertical: true)
                        Text(part.reason).font(.caption).foregroundStyle(.secondary)
                    }.accessibilityElement(children: .combine)
                }
                if !code.isEmpty {
                    CodeRows(rows: Array(code.prefix(400)), path: node.path, style: style).equatable()
                        .padding(.vertical, 8).background(palette.canvas, in: RoundedRectangle(cornerRadius: 8))
                    if code.count > 400 { Text(L("{0} more lines", String(code.count - 400))).foregroundStyle(.secondary) }
                }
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

    private func said(_ path: String, _ knowledge: Knowledge) -> String? {
        session.trail.visits.last { $0.kind == .change && $0.said != nil && knowledge.place($0.place) == path }?.said
    }
}

/// The boxes and their arrows. If they do not fit, first they get smaller, and then it goes to what matters.
private struct FlowCanvas: View {
    let flow: Flow
    let lit: Set<String>
    let stage: Flow.Stage
    let past: Bool
    /// Everything looks the same, so the drawing does not give the answer away.
    var guessing = false
    var looked: Set<String> = []
    @Binding var chosen: String?
    let palette: Palette
    let reader: FlowReader
    @State private var handle = ScrollHandle()
    /// The zoom when two fingers touch.
    @State private var pinched: Double?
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
    private var target: String {
        let first = flow.nodes.filter { lit.contains($0.id) }.min { ($0.column, $0.row) < ($1.column, $1.row) }?.id
        return (stage == .understand ? chosen : first) ?? flow.focus
    }

    var body: some View {
        let seats = flow.seats, columns = CGFloat((seats.keys.max() ?? 0) + 1), rows = CGFloat(seats.values.max() ?? 1)
        let size = CGSize(width: columns * (Self.box.width + Self.gap.width) - Self.gap.width + Self.margin * 2,
                          height: rows * (Self.box.height + Self.gap.height) - Self.gap.height + Self.margin * 2 + 20)
        GeometryReader { proxy in
            let whole = min(proxy.size.width / size.width, proxy.size.height / size.height)
            let scale = reader.zoom.map { CGFloat($0) } ?? min(1.15, max(0.7, whole)), last = Double(max(1, columns - 1))
            let show = { (id: String, moving: Bool) in
                guard let node = flow.node(id) else { return }
                handle.show(center(node.column, node.row, seats, size), of: size, at: scale, moving: moving && !still)
            }
            ScrollView([.horizontal, .vertical]) {
                ZStack(alignment: .topLeading) {
                    ForEach(flow.edges) { edge in arrow(edge, points(edge, seats, size), last) }
                    ForEach(flow.nodes) { node in box(node, scale).position(scaled(center(node.column, node.row, seats, size), scale)) }
                }
                .frame(width: size.width * scale, height: size.height * scale)
                .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
                .background(ScrollProbe(handle: handle))
                .contentShape(Rectangle())
                // With a mouse, the paper is what you take to move it.
                .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global).onChanged { handle.drag($0.translation) }.onEnded { _ in handle.drop() })
            }
            .scrollBounceBehavior(.basedOnSize, axes: [.horizontal, .vertical])
            .environment(\.flowScale, scale)
            .simultaneousGesture(MagnifyGesture().onChanged { value in
                let from = pinched ?? Double(scale)
                pinched = from
                reader.zoom = min(FlowReader.zooms.upperBound, max(min(FlowReader.zooms.lowerBound, whole), from * value.magnification))
            }.onEnded { _ in pinched = nil })
            .onAppear { reader.shown = scale; reader.whole = whole; show(target, false); run() }
            .onChange(of: whole) { reader.whole = whole }
            .onChange(of: scale) { old, new in
                reader.shown = new
                guard reader.zoom != nil else { return }
                // Two fingers keep what is under them. The buttons go to the function that you are looking at.
                if pinched != nil { handle.keep(size, from: old, to: new) } else { show(chosen ?? flow.focus, false) }
            }
            .onChange(of: flow.id) { show(target, false) }
            .onChange(of: proxy.size) { show(target, false) }
            .onChange(of: stage) {
                show(target, true)
                run()
            }
            .onChange(of: past) { run() }
            .overlay(alignment: .bottomTrailing) { tools(scale) }
        }
    }

    private func tools(_ scale: CGFloat) -> some View {
        HStack(spacing: 0) {
            tool("minus", L("Zoom out"), "⌘−") { reader.zoom(by: 1 / 1.2) }
            Button { reader.zoom = nil } label: { Text((Double(scale)).formatted(.percent.precision(.fractionLength(0)))).monospacedDigit().frame(width: 50, height: 28).contentShape(Rectangle()) }
                .help(L("Size that reads well"))
            tool("plus", L("Zoom in"), "⌘+") { reader.zoom(by: 1.2) }
            Divider().frame(height: 16)
            tool("arrow.up.left.and.down.right.and.arrow.up.right.and.down.left", L("See all of it"), "⌘0") { reader.zoomToFit() }
        }
        .buttonStyle(.plain).font(.callout).background(palette.sidebar, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.separator)).padding(14)
    }

    private func tool(_ symbol: String, _ title: String, _ keys: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 32, height: 28).contentShape(Rectangle()) }
            .accessibilityLabel(title).help("\(title)  \(keys)")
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
            let state = guessing ? Flow.Edge.State.same : edge.state
            let color = state == .added ? palette.added : state == .removed ? palette.removed : on ? palette.tint : .secondary
            ArrowView(points: points, style: StrokeStyle(lineWidth: state == .same ? 1.5 : 2.5, lineCap: .round, lineJoin: .round, dash: edge.possible ? [2, 6] : state == .removed ? [7, 6] : []),
                      color: color, dot: on && !still, start: Double(flow.node(edge.from)?.column ?? 0) / last, end: Double(flow.node(edge.to)?.column ?? 0) / last, progress: progress)
                .opacity(on ? 1 : 0.22).accessibilityHidden(true).transition(.opacity)
        }
    }

    // MARK: Boxes

    private func label(_ node: Flow.Node) -> (text: String, color: Color)? {
        if guessing { return nil }
        let mark = looked.contains(node.id) ? " ✓" : ""
        switch node.role {
        case .changed: return (L("Changed") + mark, palette.signal)
        case .added: return (L("New") + mark, palette.added)
        case .removed: return (L("Gone") + mark, palette.removed)
        case .way, .near: return node.view && node.place == nil ? (L("View"), .secondary) : node.entry ? (L("Beginning"), .secondary) : nil
        }
    }

    private func box(_ node: Flow.Node, _ scale: CGFloat) -> some View {
        // Below what reads well, the letters get smaller with their box.
        let small = min(1, scale / 0.7), big = max(1, scale)
        let on = lit.contains(node.id), absent = past ? node.role == .added : node.role == .removed && stage != .understand
        let different = node.different && !guessing
        let label = label(node), color = different ? label?.color ?? palette.tint : on ? palette.tint : Color.secondary.opacity(0.5)
        return Button { chosen = node.id } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: node.label.name).font(.system(size: max(11, 13 * scale) * small, weight: .semibold, design: .monospaced)).strikethrough(node.role == .removed && !guessing).truncationMode(.middle)
                Text(verbatim: node.label.owner).font(.system(size: max(10, 11 * scale) * small)).foregroundStyle(.secondary)
            }
            .lineLimit(1).padding(.horizontal, 13 * scale).frame(width: Self.box.width * scale, height: Self.box.height * scale, alignment: .leading)
            .background(node.id == chosen ? palette.tint.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 11))
            .background(palette.sidebar, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(color, lineWidth: different ? 2 : 1.3))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topLeading) {
            if let label { Text(label.text).font(.system(size: 11 * small * big, weight: .semibold)).foregroundStyle(label.color).fixedSize().offset(x: 3, y: -17 * small * big) }
        }
        .overlay(alignment: .topTrailing) {
            if let part = node.place { Text(verbatim: part.label).font(.system(size: 11 * small * big, weight: .medium)).foregroundStyle(.secondary).fixedSize().offset(x: -3, y: -17 * small * big) }
        }
        .opacity(absent ? guessing ? 0 : 0.08 : on ? 1 : 0.4)
        .allowsHitTesting(!(absent && guessing)).accessibilityHidden(absent && guessing)
        .help("\(node.title)\n\(node.path):\(node.line)")
        .accessibilityLabel([node.title, label?.text ?? "", node.place?.title ?? "", node.path].filter { !$0.isEmpty }.joined(separator: ", "))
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

/// The scroll of the drawing, to move it by hand and to keep in the middle what you were looking at.
@MainActor private final class ScrollHandle {
    weak var view: NSView?
    private var start: CGPoint?
    private var scroll: NSScrollView? { view?.enclosingScrollView }

    private func go(_ point: CGPoint, moving: Bool = false) {
        guard let scroll, let document = scroll.documentView else { return }
        let seen = scroll.contentView.bounds.size
        let next = CGPoint(x: min(max(0, point.x), max(0, document.frame.width - seen.width)), y: min(max(0, point.y), max(0, document.frame.height - seen.height)))
        guard !moving else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.35
                context.allowsImplicitAnimation = true
                scroll.contentView.animator().setBoundsOrigin(next)
            }
            scroll.reflectScrolledClipView(scroll.contentView)
            return
        }
        scroll.contentView.scroll(to: next)
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    func drag(_ move: CGSize) {
        guard let scroll else { return }
        let from = start ?? scroll.contentView.bounds.origin
        start = from
        go(CGPoint(x: from.x - move.width, y: from.y - move.height))
    }

    func drop() { start = nil }

    /// Puts a point of the drawing in the middle.
    func show(_ point: CGPoint, of size: CGSize, at scale: CGFloat, moving: Bool) {
        // The drawing has its new size after this turn.
        DispatchQueue.main.async { [weak self] in
            guard let self, let scroll else { return }
            scroll.layoutSubtreeIfNeeded()
            let seen = scroll.contentView.bounds.size
            // What fits is in the middle, with an empty margin around it.
            let side: CGFloat = max(0, seen.width - size.width * scale) / 2, top: CGFloat = max(0, seen.height - size.height * scale) / 2
            let x: CGFloat = point.x * scale + side - seen.width / 2, y: CGFloat = point.y * scale + top - seen.height / 2
            go(CGPoint(x: x, y: y), moving: moving)
        }
    }

    func keep(_ size: CGSize, from old: CGFloat, to new: CGFloat) {
        guard let scroll, old > 0 else { return }
        let seen = scroll.contentView.bounds
        func place(_ origin: CGFloat, _ length: CGFloat, _ whole: CGFloat) -> CGFloat {
            let before: CGFloat = max(0, length - whole * old) / 2, after: CGFloat = max(0, length - whole * new) / 2
            let middle: CGFloat = (origin + length / 2 - before) / old
            return middle * new + after - length / 2
        }
        let next = CGPoint(x: place(seen.minX, seen.width, size.width), y: place(seen.minY, seen.height, size.height))
        DispatchQueue.main.async { [weak self] in self?.scroll?.layoutSubtreeIfNeeded(); self?.go(next) }
    }
}

private struct ScrollProbe: NSViewRepresentable {
    let handle: ScrollHandle
    func makeNSView(context: Context) -> NSView { let view = NSView(); handle.view = view; return view }
    func updateNSView(_ view: NSView, context: Context) { handle.view = view }
}

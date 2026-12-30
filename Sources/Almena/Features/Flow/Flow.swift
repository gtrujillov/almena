import CodeFacts
import Foundation

/// The way from where something begins to what has changed, as you would draw it: this screen calls this, which calls this.
struct Flow: Equatable, Sendable, Identifiable {
    enum Role: Sendable { case changed, added, removed, way, near }
    struct Node: Equatable, Sendable, Identifiable {
        let id: String
        var title: String
        var path: String
        /// Where it is now, or where it was.
        var line: Int
        var end: Int
        var role: Role
        var view = false
        /// Nothing in the project calls it.
        var entry = false
        var tests = 0
        /// Which part of the project it is, if its names tell.
        var place: Architecture.Place?
        var column = 0
        var row = 0
        /// The two lines of its box: what it is called, and whose it is.
        var label: (name: String, owner: String) {
            // What a file does by itself is called like the file.
            if title == (path as NSString).lastPathComponent { return (title, (path as NSString).deletingLastPathComponent) }
            let parts = title.split(separator: ".").map(String.init)
            return (parts.last ?? title, parts.count > 1 ? parts.dropLast().joined(separator: ".") : (path as NSString).lastPathComponent)
        }
        var different: Bool { role == .changed || role == .added || role == .removed }
    }
    struct Seat: Hashable, Sendable { let column: Int, row: Int }
    struct Edge: Equatable, Sendable, Identifiable {
        enum State: Sendable { case same, added, removed }
        let from: String, to: String
        var state: State
        /// Only the name says so.
        var possible: Bool
        /// The places that it goes through in the columns that it crosses.
        var bends: [Seat] = []
        var id: String { from + "→" + to }
    }

    var nodes: [Node]
    var edges: [Edge]
    /// Where what changed can be noticed: the views and beginnings that reach it.
    var reach: [String]
    /// The change with the most news.
    var focus = ""
    /// More than what fits.
    var hidden = 0
    var id: String { nodes.filter(\.different).map(\.id).joined(separator: "|") }

    /// It can only be guessed if the change is in something that was there, and it is not the only one.
    var guessable: Bool {
        let old = nodes.filter { $0.role != .added }
        return old.count > 2 && old.contains(where: \.different) && !old.allSatisfy(\.different)
    }

    /// How many places each column has.
    var seats: [Int: Int] {
        Dictionary(grouping: nodes.map { Seat(column: $0.column, row: $0.row) } + edges.flatMap(\.bends), by: \.column).mapValues(\.count)
    }

    func node(_ id: String) -> Node? { nodes.first { $0.id == id } }

    /// The moments of whoever looks for a problem: where it is, how it gets there, what is not, what it was and where it can be noticed.
    enum Stage: Int, CaseIterable, Sendable { case locate, trace, narrow, understand, reach }

    var stages: [Stage] { Stage.allCases.filter { $0 != .narrow || nodes.contains { $0.role == .near } } }

    /// What is lit in each moment.
    func lit(_ stage: Stage, about chosen: String? = nil) -> Set<String> {
        let way = nodes.filter { $0.role != .near }
        switch stage {
        case .locate:
            let first = way.filter { one in !edges.contains { $0.to == one.id && node($0.from)?.role != .near } }
            return Set((first.isEmpty ? way.filter { $0.column == way.map(\.column).min() } : first).map(\.id))
        case .trace: return Set(way.filter { $0.role != .added }.map(\.id))
        case .narrow: return Set(nodes.filter { $0.role == .near }.map(\.id))
        case .understand:
            return Set(nodes.filter(\.different).map(\.id)).union(edges.filter { $0.state != .same || $0.from == chosen || $0.to == chosen }.flatMap { [$0.from, $0.to] })
        case .reach:
            // Everything that leads to the change.
            var found = Set(nodes.filter(\.different).map(\.id)), grew = true
            while grew { grew = false; for edge in edges where edge.state != .removed && found.contains(edge.to) && found.insert(edge.from).inserted { grew = true } }
            return found
        }
    }

    /// What it stopped using and what it uses now. Only facts: the reasons are of the agent and yours.
    func news(of id: String) -> (gone: [String], new: [String]) {
        func titles(_ state: Edge.State) -> [String] { edges.filter { $0.from == id && $0.state == state }.compactMap { node($0.to)?.title } }
        return (titles(.removed), titles(.added))
    }
}

/// A function that is not as it was when the task began, drawn or not.
struct FunctionChange: Equatable, Sendable, Identifiable {
    /// What stands for the code of a function that is no longer there.
    static let gone = "gone"
    let id: String, title: String, path: String
    /// Its code when the task began, or nothing if it is new.
    let before: String
    let after: String
}

struct FlowChart: Equatable, Sendable {
    var flows: [Flow] = []
    /// Every function that changed, without the tests.
    var changes: [FunctionChange] = []
    /// Files that changed without touching a function that can be drawn.
    var others: [String] = []
    /// In which parts of the project the change falls, with any language.
    var layers: [Architecture.Layer] = []
    /// Changed files whose part is not known.
    var unknown: [String] = []

    private static let views: Set = ["View", "NSViewRepresentable", "UIViewRepresentable", "UIViewControllerRepresentable", "ViewController", "UIViewController", "NSViewController",
                                     "UITableViewController", "UICollectionViewController", "App", "Scene", "Widget", "ViewModifier",
                                     "Component", "PureComponent", "LitElement", "HTMLElement", "Activity", "AppCompatActivity", "ComponentActivity", "Fragment"]
    private static let most = 14, cores = 7

    init() {}

    static func draws(_ place: CodeGraph.Place, in graph: CodeGraph) -> Bool {
        place.symbol.view || !place.symbol.container.isEmpty && graph.inherits(place, from: views)
    }

    static func title(_ place: CodeGraph.Place, view: Bool) -> String {
        let symbol = place.symbol
        if symbol.name == "body", view { return symbol.container }
        return (symbol.container.isEmpty ? "" : symbol.container + ".") + (symbol.shown ?? CodeGraph.base(symbol.name)) + (symbol.kind == .function ? "()" : "")
    }

    init(before: [FileFacts], after: [FileFacts], changed: [String], architecture: Architecture = Architecture(), moved: [String: String] = [:]) {
        layers = architecture.layers(changed)
        unknown = changed.filter { architecture.place($0) == nil && Architecture.reads($0) }
        let old = CodeGraph(before, moved: moved), new = CodeGraph(after)
        func test(_ place: CodeGraph.Place) -> Bool { place.symbol.test || Attention.isTest(place.path) }
        func place(_ id: String) -> CodeGraph.Place? { new.places[id] ?? old.places[id] }
        var roles: [String: Flow.Role] = [:]
        for (id, now) in new.places where !test(now) {
            guard let was = old.places[id] else { roles[id] = .added; continue }
            if was.symbol.print != now.symbol.print { roles[id] = .changed }
        }
        for (id, was) in old.places where new.places[id] == nil && !test(was) { roles[id] = .removed }

        func edge(_ from: String, _ to: String) -> Flow.Edge? {
            let link = CodeGraph.Link(from: from, to: to), was = old.links[link], now = new.links[link]
            guard let sure = now ?? was else { return nil }
            return Flow.Edge(from: from, to: to, state: was == nil ? .added : now == nil ? .removed : .same, possible: !sure)
        }
        func union(_ one: [String]?, _ two: [String]?) -> [String] {
            var seen = Set<String>()
            return ((one ?? []) + (two ?? [])).filter { seen.insert($0).inserted && place($0).map { !test($0) } == true }
        }
        let callers = { (id: String) in union(new.callers[id], old.callers[id]) }, callees = { (id: String) in union(new.callees[id], old.callees[id]) }
        func isView(_ id: String) -> Bool { place(id).map { Self.draws($0, in: new.places[id] != nil ? new : old) } ?? false }
        changes = roles.keys.sorted().compactMap { id in
            place(id).map { FunctionChange(id: id, title: Self.title($0, view: isView(id)), path: $0.path, before: old.places[id]?.symbol.print ?? "",
                                           after: new.places[id]?.symbol.print ?? FunctionChange.gone) }
        }

        // What changed and is connected is one flow.
        var pending = Set(roles.keys), groups: [[String]] = []
        while let first = pending.min() {
            var group: [String] = [], queue = [first]
            pending.remove(first)
            while let next = queue.popLast() {
                group.append(next)
                for other in callers(next) + callees(next) where pending.remove(other) != nil { queue.append(other) }
            }
            groups.append(group)
        }
        // The one with more news goes first.
        func weight(_ id: String) -> Int { (roles[id] == .changed ? 3 : 2) + (callers(id) + callees(id)).filter { edge($0, id)?.state == .added || edge(id, $0)?.state != .same && edge(id, $0) != nil }.count }
        groups.sort { ($0.map(weight).reduce(0, +), $1.min() ?? "") > ($1.map(weight).reduce(0, +), $0.min() ?? "") }

        for group in groups {
            let core = group.sorted { (-weight($0), $0) < (-weight($1), $1) }
            var chosen = Array(core.prefix(Self.cores)), kept = Set(chosen)
            func keep(_ id: String) { if chosen.count < Self.most, kept.insert(id).inserted { chosen.append(id) } }
            var reach: [String] = []
            // The shortest way up from each change to where it begins.
            for start in chosen {
                var from: [String: String] = [:], level = [start], seen: Set = [start], tops: [String] = []
                while !level.isEmpty {
                    var next: [String] = []
                    for id in level {
                        let above = callers(id)
                        if above.isEmpty || isView(id) && id != start { tops.append(id) }
                        if isView(id), id != start { continue }
                        for other in above where seen.insert(other).inserted { from[other] = id; next.append(other) }
                    }
                    level = next
                }
                // In a circle of calls there is no beginning, but there is still who calls it.
                if tops.isEmpty { tops = Array(callers(start).prefix(2)) }
                for top in tops where top != start && !reach.contains(top) { reach.append(top) }
                for top in tops.sorted(by: { isView($0) && !isView($1) }).prefix(2) {
                    var way = [top]
                    while let next = from[way.last!] { way.append(next) }
                    if way.count <= 6 { way.forEach(keep) } else { way.suffix(3).forEach(keep) }
                }
            }
            // What it stopped using and what it uses now tells why.
            for id in core.prefix(Self.cores) { for other in callees(id) where edge(id, other)?.state != .same && !new.common(other) { keep(other) } }
            for id in core.prefix(Self.cores) { 
                for other in callees(id).filter({ !new.common($0) }).prefix(3) {
                    keep(other)
                    // Behind a promise, who works is what matters.
                    if place(other)?.symbol.promise == true, callees(other).count == 1 { keep(callees(other)[0]) }
                }
            }

            var nodes = chosen.compactMap { id -> Flow.Node? in
                guard let place = place(id) else { return nil }
                let view = isView(id), symbol = place.symbol
                let used = Set((new.callers[id] ?? []).filter { new.places[$0].map(test) == true })
                return Flow.Node(id: id, title: Self.title(place, view: view), path: place.path, line: symbol.line, end: symbol.end, role: roles[id] ?? .near, view: view, entry: callers(id).isEmpty, tests: used.count, place: architecture.place(place.path, type: symbol.container))
            }
            var edges: [Flow.Edge] = []
            for one in chosen { for two in chosen where one != two { if let edge = edge(one, two) { edges.append(edge) } } }
            // What leads to a change is on the way; the rest is only next to it.
            var way = Set(group), grew = true
            while grew { grew = false; for edge in edges where way.contains(edge.to) && way.insert(edge.from).inserted { grew = true } }
            for index in nodes.indices where nodes[index].role == .near && way.contains(nodes[index].id) { nodes[index].role = .way }
            Self.arrange(&nodes, &edges)
            flows.append(Flow(nodes: nodes, edges: edges, reach: reach.compactMap { id in place(id).map { 
                let own = $0.symbol.shown ?? CodeGraph.base($0.symbol.name)
                return isView(id) && own == "body" ? $0.symbol.container : $0.symbol.container.isEmpty ? own : "\($0.symbol.container).\(own)"
            } }.sorted(), focus: core[0], hidden: max(0, group.count - Self.cores)))
        }
        let drawn = Set(roles.keys.compactMap { place($0)?.path })
        others = changed.filter { !drawn.contains($0) }
    }

    /// Whoever calls is to the left of what it calls, and with as few crossings as possible.
    static func arrange(_ nodes: inout [Flow.Node], _ edges: inout [Flow.Edge]) {
        let index = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($1.id, $0) })
        // A function can end up calling itself: those edges do not move anything.
        var out: [String: [String]] = [:], state: [String: Int] = [:], order: [String] = []
        for edge in edges { out[edge.from, default: []].append(edge.to) }
        func visit(_ id: String) {
            state[id] = 1
            out[id] = (out[id] ?? []).filter { next in
                if state[next] == 1 { return false }
                if state[next] == nil { visit(next) }
                return true
            }
            state[id] = 2
            order.append(id)
        }
        for node in nodes.sorted(by: { ($0.entry ? 0 : 1, $0.id) < ($1.entry ? 0 : 1, $1.id) }) where state[node.id] == nil { visit(node.id) }
        for id in order.reversed() { for next in out[id] ?? [] { nodes[index[next]!].column = max(nodes[index[next]!].column, nodes[index[id]!].column + 1) } }
        // Nobody calls it from here, so it goes next to what it calls.
        for id in order.reversed() where !edges.contains(where: { $0.to == id }) {
            if let first = (out[id] ?? []).map({ nodes[index[$0]!].column }).min() { nodes[index[id]!].column = max(0, first - 1) }
        }
        // A long arrow keeps a free place in each column that it crosses, so it does not go behind other boxes.
        struct Item { let id: String, column: Int; var row = 0 }
        var items = nodes.map { Item(id: $0.id, column: $0.column) }, joins: [(from: String, to: String)] = []
        for edge in edges {
            let start = nodes[index[edge.from]!].column, end = nodes[index[edge.to]!].column
            var last = edge.from
            if end > start + 1 {
                for column in (start + 1)..<end {
                    let id = "\(edge.id) \(column)"
                    items.append(Item(id: id, column: column))
                    joins.append((last, id))
                    last = id
                }
            }
            joins.append((last, edge.to))
        }
        items.sort { ($0.column, $0.id) < ($1.column, $1.id) }
        let seat = Dictionary(uniqueKeysWithValues: items.enumerated().map { ($1.id, $0) }), columns = Set(items.map(\.column)).sorted()
        func number(_ column: Int, by place: (Item) -> Double) {
            let members = items.indices.filter { items[$0].column == column }.map { ($0, place(items[$0])) }.sorted { ($0.1, items[$0.0].id) < ($1.1, items[$1.0].id) }
            for (row, member) in members.enumerated() { items[member.0].row = row }
        }
        for column in columns { number(column) { _ in 0 } }
        for pass in 0..<6 {
            let forward = pass.isMultiple(of: 2)
            for column in forward ? columns : columns.reversed() {
                let count = Dictionary(grouping: items, by: \.column).mapValues(\.count)
                number(column) { item in
                    let near = joins.compactMap { $0.to == item.id ? items[seat[$0.from]!] : $0.from == item.id ? items[seat[$0.to]!] : nil }.filter { forward ? $0.column < column : $0.column > column }
                    // Columns are drawn from their middle, so that is what is compared.
                    let own = Double(item.row) - Double(count[column]! - 1) / 2
                    return near.isEmpty ? own : near.map { Double($0.row) - Double(count[$0.column]! - 1) / 2 }.reduce(0, +) / Double(near.count)
                }
            }
        }
        for place in nodes.indices { nodes[place].row = items[seat[nodes[place].id]!].row }
        for place in edges.indices {
            let start = nodes[index[edges[place].from]!].column, end = nodes[index[edges[place].to]!].column
            if end > start + 1 { edges[place].bends = ((start + 1)..<end).map { Flow.Seat(column: $0, row: items[seat["\(edges[place].id) \($0)"]!].row) } }
        }
    }
}

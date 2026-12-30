import CodeFacts
import Foundation

/// Who calls whom in a project, at one moment. It comes from the text of the code: nothing is run and no model is asked.
struct CodeGraph: Sendable {
    struct Place: Sendable, Equatable {
        let id: String
        let path: String
        let symbol: FileFacts.Symbol
    }
    struct Link: Hashable, Sendable { let from: String, to: String }

    private(set) var places: [String: Place] = [:]
    /// What many functions use says nothing about any of them.
    func common(_ id: String) -> Bool { (callers[id]?.count ?? 0) > 25 }

    /// True if the text leaves no doubt. If not, it is the only one with that name.
    private(set) var links: [Link: Bool] = [:]
    private(set) var callers: [String: [String]] = [:]
    private(set) var callees: [String: [String]] = [:]

    private struct Kind { var inherits: [String] = [], fields: [String: [String]] = [:], members: [String: [String]] = [:] }
    private var kinds: [String: Kind] = [:]
    private var loose: [String: [String]] = [:]
    private var names: [String: [String]] = [:]

    init(_ files: [FileFacts]) {
        var order: [String] = []
        for file in files.sorted(by: { $0.path < $1.path }) {
            for symbol in file.symbols {
                if symbol.kind == .type {
                    kinds[symbol.name, default: Kind()].inherits += symbol.inherits
                    kinds[symbol.name]?.fields.merge(symbol.fields) { old, _ in old }
                    continue
                }
                var id = symbol.container.isEmpty ? symbol.name : "\(symbol.container).\(symbol.name)", copy = 1
                while places[id] != nil { copy += 1; id = "\(symbol.container).\(symbol.name)#\(copy)" }
                places[id] = Place(id: id, path: file.path, symbol: symbol)
                order.append(id)
                let base = Self.base(symbol.name)
                if symbol.container.isEmpty { loose[base, default: []].append(id) } else { kinds[symbol.container, default: Kind()].members[base, default: []].append(id) }
                names[base, default: []].append(id)
            }
        }
        for id in order {
            for use in places[id]!.symbol.uses {
                guard let (target, sure) = resolve(use, from: places[id]!.symbol), target != id else { continue }
                let link = Link(from: id, to: target)
                if links[link] == nil { callees[id, default: []].append(target); callers[target, default: []].append(id) }
                links[link] = sure || links[link] == true
                // Whoever keeps the promise is who works. With many, the text does not tell which one.
                guard places[target]!.symbol.promise else { continue }
                let name = places[target]!.symbol.name, kind = places[target]!.symbol.container
                let keepers = kinds.filter { $0.value.inherits.contains(kind) }.keys.sorted().compactMap { "\($0).\(name)" }.filter { places[$0] != nil }
                for keeper in keepers where keepers.count <= 3 && links[Link(from: target, to: keeper)] == nil {
                    links[Link(from: target, to: keeper)] = false
                    callees[target, default: []].append(keeper)
                    callers[keeper, default: []].append(target)
                }
            }
        }
    }

    func inherits(_ kind: String, from names: Set<String>) -> Bool {
        var pending = [kind], seen = Set<String>()
        while let next = pending.popLast() {
            guard seen.insert(next).inserted else { continue }
            let parents = kinds[next]?.inherits ?? []
            if parents.contains(where: names.contains) { return true }
            pending += parents
        }
        return false
    }

    static func base(_ name: String) -> String { String(name.prefix { $0 != "(" }) }

    // MARK: Names

    private func member(_ name: String, of kind: String, _ depth: Int = 0) -> String? {
        guard depth < 6, let known = kinds[kind] else { return nil }
        if let found = pick(known.members[Self.base(name)] ?? [], name) { return found }
        for parent in known.inherits { if let found = member(name, of: parent, depth + 1) { return found } }
        return nil
    }

    private func field(_ name: String, of kind: String, _ depth: Int = 0) -> (chain: [String], kind: String)? {
        guard depth < 6, let known = kinds[kind] else { return nil }
        if let found = known.fields[name] { return (found, kind) }
        for parent in known.inherits { if let found = field(name, of: parent, depth + 1) { return found } }
        return nil
    }

    /// With several of the same name, the one whose labels contain the ones that were written. The others can have a default value.
    private func pick(_ ids: [String], _ name: String) -> String? {
        guard ids.count > 1, name.hasSuffix(")") else { return ids.first }
        func labels(_ name: String) -> [Substring] { name.drop { $0 != "(" }.dropFirst().dropLast().split(separator: ":") }
        let asked = labels(name)
        func fits(_ id: String) -> Bool {
            var rest = labels(places[id]!.symbol.name)[...]
            for label in asked { guard let place = rest.firstIndex(of: label) else { return false }; rest = rest[(place + 1)...] }
            return true
        }
        return ids.filter(fits).min { labels($0).count < labels($1).count } ?? ids.first
    }

    /// What kind of value a chain gives.
    private func value(_ chain: ArraySlice<String>, in kind: String, _ locals: [String: [String]], _ depth: Int) -> String? {
        guard depth < 12, let last = chain.last else { return nil }
        if chain.count == 1 {
            if last.hasPrefix(":") { return String(last.dropFirst()) }
            if last == "self" || last == "Self" { return kind }
            if last == "super" { return kinds[kind]?.inherits.first }
            if last.hasSuffix(")") {
                let base = Self.base(last)
                if kinds[base] != nil { return base }
                return (member(last, of: kind) ?? pick(loose[base] ?? [], last)).flatMap { places[$0]?.symbol.returns } ?? (base.first?.isUppercase == true ? base : nil)
            }
            if let local = locals[last] { return value(local[...], in: kind, locals.filter { $0.key != last }, depth + 1) }
            if let field = field(last, of: kind) { return value(field.chain[...], in: field.kind, [:], depth + 1) }
            if let own = member(last, of: kind) { return places[own]?.symbol.returns }
            return last.first?.isUppercase == true ? last : loose[last]?.first.flatMap { places[$0]?.symbol.returns }
        }
        guard let owner = value(chain.dropLast(), in: kind, locals, depth + 1) else { return nil }
        if let field = field(last, of: owner) { return value(field.chain[...], in: field.kind, [:], depth + 1) }
        if let own = member(last, of: owner) { return places[own]?.symbol.returns.map { $0 == "Self" ? owner : $0 } }
        return kinds[Self.base(last)] != nil ? Self.base(last) : nil
    }

    private func resolve(_ use: [String], from symbol: FileFacts.Symbol) -> (String, Bool)? {
        guard let last = use.last else { return nil }
        let base = Self.base(last), kind = symbol.container
        /// Creating a view shows it. Creating something else only matters if that runs code.
        func created() -> String? {
            guard last.hasSuffix(")"), kinds[base] != nil else { return nil }
            return places["\(base).body"] != nil ? "\(base).body" : member("init" + last.dropFirst(base.count), of: base)
        }
        if use.count == 1 {
            if symbol.locals[last] != nil { return nil }
            if let found = created() ?? member(last, of: kind) ?? pick(loose[base] ?? [], last) { return (found, true) }
            return nil
        }
        if let owner = value(use.dropLast(), in: kind, symbol.locals, 0) {
            // It belongs to macOS or to a library.
            guard kinds[owner] != nil else { return nil }
            return (member(last, of: owner) ?? created()).map { ($0, true) }
        }
        // Only the name is left. Many names of macOS are the same, so all of it must be equal.
        guard last.hasSuffix(")"), base.count > 4, let all = names[base], all.count == 1, let place = places[all[0]],
              place.symbol.kind == .function, place.symbol.name == last, !place.symbol.container.isEmpty else { return nil }
        return (all[0], false)
    }
}

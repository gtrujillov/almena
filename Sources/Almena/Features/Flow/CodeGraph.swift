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

    /// What each file takes from others.
    private var imports: [String: [String: [String]]] = [:]
    /// The files by their name and by the names of their folders.
    private var stems: [String: [String]] = [:]
    private var language = SourceLanguage.swift
    /// The projects with several languages have a graph for each one: the same name is not the same thing.
    private var parts: [String: CodeGraph] = [:]
    private var kept: [String: [String]] = [:]
    /// Each type with all that it comes from.
    private var family: [String: [String]] = [:]

    private struct Kind { var inherits: [String] = [], fields: [String: [String]] = [:], members: [String: [String]] = [:] }
    private var kinds: [String: Kind] = [:]
    private var loose: [String: [String]] = [:]
    private var names: [String: [String]] = [:]

    /// `moved` has where each file that changed its place is now.
    init(_ files: [FileFacts], moved: [String: String] = [:]) {
        let families = Dictionary(grouping: files) { SourceLanguage($0.path)?.family ?? "" }
        if families.count > 1 {
            for (family, files) in families {
                let graph = CodeGraph(files, moved: moved)
                parts[family] = graph
                // Each file belongs to only one, but the names of Swift do not tell their file.
                places.merge(graph.places) { one, _ in one }
                links.merge(graph.links) { one, _ in one }
                callers.merge(graph.callers) { one, _ in one }
                callees.merge(graph.callees) { one, _ in one }
            }
            return
        }
        language = files.first.flatMap { SourceLanguage($0.path) } ?? .swift
        var order: [String] = []
        if language != .swift {
            for file in files {
                imports[file.path] = file.imports
                for name in Set(Self.folders(file.path)) { stems[name, default: []].append(file.path) }
            }
        }
        for file in files.sorted(by: { $0.path < $1.path }) {
            for symbol in file.symbols {
                if symbol.kind == .type {
                    kinds[symbol.name, default: Kind()].inherits += symbol.inherits
                    kinds[symbol.name]?.fields.merge(symbol.fields) { old, _ in old }
                    continue
                }
                let own = symbol.container.isEmpty ? symbol.name : "\(symbol.container).\(symbol.name)"
                // In the other languages, two files can have the same name with nothing in common.
                let first = language == .swift ? own : "\(moved[file.path] ?? file.path):\(own)"
                var id = first, copy = 1
                while places[id] != nil { copy += 1; id = "\(language == .swift ? "\(symbol.container).\(symbol.name)" : first)#\(copy)" }
                places[id] = Place(id: id, path: file.path, symbol: symbol)
                order.append(id)
                let base = Self.base(symbol.name)
                if symbol.container.isEmpty { loose[base, default: []].append(id) } else { kinds[symbol.container, default: Kind()].members[base, default: []].append(id) }
                names[base, default: []].append(id)
            }
        }
        for kind in kinds.keys { family[kind] = parents(of: kind) }
        for id in order {
            for use in places[id]!.symbol.uses {
                guard let (target, sure) = resolve(use, from: places[id]!), target != id else { continue }
                let link = Link(from: id, to: target)
                if links[link] == nil { callees[id, default: []].append(target); callers[target, default: []].append(id) }
                links[link] = sure || links[link] == true
                // Whoever keeps the promise is who works. With many, the text does not tell which one.
                guard places[target]!.symbol.promise else { continue }
                let keepers = keepers(of: target)
                for keeper in keepers where keepers.count <= 3 && links[Link(from: target, to: keeper)] == nil {
                    links[Link(from: target, to: keeper)] = false
                    callees[target, default: []].append(keeper)
                    callers[keeper, default: []].append(target)
                }
            }
        }
    }

    func inherits(_ place: Place, from names: Set<String>) -> Bool {
        if let part = parts[SourceLanguage(place.path)?.family ?? ""] { return part.inherits(place, from: names) }
        let kind = place.symbol.container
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

    private mutating func keepers(of id: String) -> [String] {
        if let known = kept[id] { return known }
        let name = places[id]!.symbol.name, kind = places[id]!.symbol.container
        // In Go nobody says it: whoever has all of its functions keeps the promise.
        let asked = language == .go ? Set(kinds[kind]?.members.keys.map { $0 } ?? []) : []
        let found = kinds.filter { $0.key != kind && ($0.value.inherits.contains(kind) || !asked.isEmpty && asked.isSubset(of: $0.value.members.keys)) }.keys.sorted()
            .compactMap { kinds[$0]?.members[Self.base(name)]?.first { places[$0]!.symbol.name == name && (language == .swift || !places[$0]!.symbol.promise) } }
        kept[id] = found
        return found
    }

    // MARK: Files

    /// `src/cart/index.ts` is `src`, `cart`.
    private static func folders(_ path: String) -> [String] {
        var parts = path.components(separatedBy: "/")
        let name = parts.removeLast(), stem = String(name.prefix { $0 != "." })
        if !["index", "__init__", "mod", "lib"].contains(stem) { parts.append(stem) }
        return parts
    }

    /// The files that an import can mean. None if it is a library.
    private func files(_ source: String, from path: String) -> Set<String> {
        let near = source.hasPrefix(".") || source.hasPrefix("@/") || source.hasPrefix("~") || source.hasPrefix("#") || source.hasPrefix("crate") || source.hasPrefix("self") || source.hasPrefix("super")
        var way = source.components(separatedBy: CharacterSet(charactersIn: language == .python ? "./" : "/")).filter { !["", ".", "..", "@", "~", "#", "crate", "self", "super"].contains($0) }
        if language == .script, let last = way.last { way[way.count - 1] = String(last.prefix { $0 != "." }) }
        if way.last == "index" { way.removeLast() }
        // `from . import cart`: what is next to it.
        guard let last = way.last else { return near ? Set(stems[Self.folders(path).dropLast().last ?? ""] ?? []) : [] }
        if language == .script, !near, way.count == 1 { return [] }
        // The first pieces of a package of Go are its address, not a folder.
        let wanted = language == .go ? [last] : way
        return Set((stems[last] ?? []).filter { file in
            let parts = Self.folders(file)
            guard parts.count >= wanted.count else { return false }
            return (0...(parts.count - wanted.count)).contains { Array(parts[$0..<($0 + wanted.count)]) == wanted }
        })
    }

    /// With several of the same name in different files, the one that can be seen from here.
    private func near(_ ids: [String], from path: String, in files: Set<String>? = nil) -> (String, Bool)? {
        var ids = ids
        if let files { ids = ids.filter { files.contains(places[$0]!.path) } }
        guard let first = ids.first else { return nil }
        // In C the code is in one file and its announcement in another.
        if let real = ids.first(where: { !places[$0]!.symbol.promise }), ids.count > 1 { ids = ids.filter { !places[$0]!.symbol.promise }; if ids.count == 1 { return (real, true) } }
        if ids.count == 1 { return (first, true) }
        if let same = ids.first(where: { places[$0]!.path == path }) { return (same, true) }
        let folder = (path as NSString).deletingLastPathComponent, beside = ids.filter { (places[$0]!.path as NSString).deletingLastPathComponent == folder }
        if let one = beside.first { return (one, beside.count == 1) }
        func common(_ id: String) -> Int { zip(places[id]!.path.components(separatedBy: "/"), path.components(separatedBy: "/")).prefix { $0 == $1 }.count }
        let best = ids.map(common).max(), closest = ids.filter { common($0) == best }
        return closest.first.map { ($0, files != nil && closest.count == 1) }
    }

    /// Without the names that the file gives to what it imports. Nil if it comes from a library.
    private func plain(_ chain: [String], from path: String) -> (chain: [String], files: Set<String>?)? {
        guard language != .swift, let first = chain.first, let source = imports[path]?[Self.base(first)], source.count == 2 else { return (chain, nil) }
        let files = files(source[0], from: path)
        guard !files.isEmpty else { return nil }
        if source[1] == "*" { return chain.count > 1 ? (Array(chain.dropFirst()), files) : nil }
        // `from services import cart` can be a file.
        if chain.count > 1, kinds[source[1]] == nil, loose[source[1]] == nil {
            let inner = files.filter { Self.folders($0).last == source[1] }
            if !inner.isEmpty { return (Array(chain.dropFirst()), inner) }
        }
        let own: String = source[1] + String(first.dropFirst(Self.base(first).count))
        return ([own] + Array(chain.dropFirst()), files)
    }

    /// Too many libraries have a function with this name.
    private static let everywhere: Set = ["append", "apply", "assert", "attach", "await", "clear", "clone", "close", "commit", "concat", "connect", "contains", "count", "create", "debug", "decode", "delete", "dispatch", "display", "emit", "encode",
                                          "equals", "error", "every", "execute", "exists", "extend", "fetch", "filter", "finish", "first", "flatMap", "flush", "forEach", "format", "getAll", "group", "handle", "includes", "indexOf", "index", "insert", "invoke",
                                          "items", "iter", "length", "listen", "match", "merge", "notify", "parse", "print", "process", "publish", "query", "raise", "reduce", "refresh", "register", "release", "remove", "render", "replace", "reset",
                                          "resolve", "reverse", "round", "search", "select", "setState", "setup", "shift", "slice", "split", "start", "status", "strip", "submit", "subscribe", "toString", "trigger", "unwrap", "update", "validate", "values",
                                          "warning", "where", "write", "yield"]

    // MARK: Names

    private func member(_ name: String, of kind: String, from: String) -> String? {
        for one in family[kind] ?? [kind] {
            let all = kinds[one]?.members[Self.base(name)] ?? []
            if language == .swift { if let found = pick(all, name) { return found } }
            else if let found = near(all, from: from) { return found.0 }
        }
        return nil
    }

    private func field(_ name: String, of kind: String) -> (chain: [String], kind: String)? {
        for one in family[kind] ?? [kind] { if let found = kinds[one]?.fields[name] { return (found, one) } }
        return nil
    }

    /// The type and all that it comes from, once each. Without that, a name that many types share never ends.
    private func parents(of kind: String) -> [String] {
        var found = [kind], seen: Set = [kind], place = 0
        while place < found.count, found.count < 60 {
            for parent in kinds[found[place]]?.inherits ?? [] where kinds[parent] != nil && seen.insert(parent).inserted { found.append(parent) }
            place += 1
        }
        return found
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
    private func value(_ whole: ArraySlice<String>, in kind: String, from: String, _ locals: [String: [String]], _ depth: Int) -> String? {
        var chain = whole
        if language != .swift, let first = whole.first, locals[Self.base(first)] == nil {
            guard let plain = plain(Array(whole), from: from) else { return nil }
            chain = plain.chain[...]
        }
        guard depth < 12, let last = chain.last else { return nil }
        if chain.count == 1 {
            if last.hasPrefix(":") { return String(last.dropFirst()) }
            if last == "self" || last == "Self" { return kind }
            if last == "super" { return kinds[kind]?.inherits.first }
            if last.hasSuffix(")") {
                let base = Self.base(last)
                if kinds[base] != nil { return base }
                return (member(last, of: kind, from: from) ?? only(base, last, from: from)).flatMap { places[$0]?.symbol.returns } ?? (base.first?.isUppercase == true ? base : nil)
            }
            if let local = locals[last] { return value(local[...], in: kind, from: from, locals.filter { $0.key != last }, depth + 1) }
            if let field = field(last, of: kind) { return value(field.chain[...], in: field.kind, from: from, [:], depth + 1) }
            if let own = member(last, of: kind, from: from) { return places[own]?.symbol.returns }
            return last.first?.isUppercase == true ? last : only(last, last, from: from).flatMap { places[$0]?.symbol.returns }
        }
        guard let owner = value(chain.dropLast(), in: kind, from: from, locals, depth + 1) else { return nil }
        if let field = field(last, of: owner) { return value(field.chain[...], in: field.kind, from: from, [:], depth + 1) }
        if let own = member(last, of: owner, from: from) { return places[own]?.symbol.returns.map { $0 == "Self" ? owner : $0 } }
        return kinds[Self.base(last)] != nil ? Self.base(last) : nil
    }

    private func only(_ base: String, _ name: String, from: String) -> String? {
        language == .swift ? pick(loose[base] ?? [], name) : near(loose[base] ?? [], from: from)?.0
    }

    private func resolve(_ written: [String], from place: Place) -> (String, Bool)? {
        let symbol = place.symbol, path = place.path, locals = symbol.locals
        guard let first = written.first else { return nil }
        let known = locals[Self.base(first)] == nil ? plain(written, from: path) : (written, nil)
        guard let (use, source) = known, let last = use.last else { return nil }
        let base = Self.base(last), kind = symbol.container
        /// Creating a view shows it. Creating something else only matters if that runs code.
        func created() -> String? {
            guard last.hasSuffix(")"), kinds[base] != nil else { return nil }
            if language != .swift { return member("init()", of: base, from: path) ?? member("render()", of: base, from: path) }
            return places["\(base).body"] != nil ? "\(base).body" : member("init" + last.dropFirst(base.count), of: base, from: path)
        }
        if use.count == 1 {
            // An imported name is never one of its own.
            if source == nil, locals[last] != nil || locals[base] != nil && language != .swift { return nil }
            if let source {
                if let found = near(loose[base] ?? [], from: path, in: source) { return found }
                return created().map { ($0, true) }
            }
            // In the others, what is of its own type is always written with `this`.
            let implicit = [.swift, .java, .kotlin, .csharp, .ruby, .c].contains(language)
            if let found = created() ?? (implicit ? member(last, of: kind, from: path) : nil) { return (found, true) }
            if language == .swift { return pick(loose[base] ?? [], last).map { ($0, true) } }
            guard let found = near(loose[base] ?? [], from: path) else { return nil }
            // These two have to import what is in another file.
            if [.script, .python].contains(language), places[found.0]!.path != path { return last.hasSuffix(")") && base.count > 4 && !Self.everywhere.contains(base) ? (found.0, false) : nil }
            return found
        }
        if let owner = value(use.dropLast(), in: kind, from: path, locals, 0) {
            // It belongs to macOS or to a library.
            guard kinds[owner] != nil else { return nil }
            return (member(last, of: owner, from: path) ?? created()).map { ($0, true) }
        }
        // `cart::total()`: a module, and its name is the one of its file.
        if language != .swift, use.count == 2, locals[use[0]] == nil, let all = loose[base] {
            let inside = Set(all.map { places[$0]!.path }.filter { Self.folders($0).contains(use[0]) })
            if let found = near(all, from: path, in: inside) { return found }
        }
        // Only the name is left. Many names of macOS are the same, so all of it must be equal.
        guard last.hasSuffix(")"), base.count > 4, let all = names[base], all.count == 1, let place = places[all[0]],
              place.symbol.kind == .function, place.symbol.name == last, !place.symbol.container.isEmpty else { return nil }
        if language != .swift, Self.everywhere.contains(base) || source != nil { return nil }
        return (all[0], false)
    }
}

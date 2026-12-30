import CodeFacts
import Darwin
import Foundation
import TreeSitter
import TreeSitterSwift

struct SourceReader {
    /// Longer files are usually generated.
    private static let maxBytes = 1_000_000
    /// A file written to be slow must not stop the others.
    private static let maxMicroseconds: UInt64 = 3_000_000
    private static let maxDepth = 220

    static func read(_ path: String, in root: String, text: String?) -> FileFacts {
        guard IndexOrder.reads(path), let data = text.map({ Data($0.utf8) }) ?? contents(path, in: root), !data.isEmpty, data.count <= maxBytes,
              let parser = ts_parser_new() else { return FileFacts(path: path, partial: true) }
        defer { ts_parser_delete(parser) }
        ts_parser_set_language(parser, tree_sitter_swift())
        ts_parser_set_timeout_micros(parser, maxMicroseconds)
        return data.withUnsafeBytes { bytes in
            guard let tree = ts_parser_parse_string(parser, nil, bytes.bindMemory(to: CChar.self).baseAddress, UInt32(data.count)) else { return FileFacts(path: path, partial: true) }
            defer { ts_tree_delete(tree) }
            let root = ts_tree_root_node(tree)
            var reader = SourceReader(bytes: bytes, facts: FileFacts(path: path, partial: ts_node_has_error(root)))
            reader.declarations(root, in: nil, 0)
            return reader.facts
        }
    }

    /// Only regular files inside the project: a link could lead anywhere.
    private static func contents(_ path: String, in root: String) -> Data? {
        guard !path.hasPrefix("/"), !path.split(separator: "/").contains("..") else { return nil }
        let descriptor = open(root + "/" + path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard descriptor >= 0 else { return nil }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= maxBytes else { return nil }
        guard let data = try? file.read(upToCount: maxBytes + 1), data.count <= maxBytes else { return nil }
        return data
    }

    private let bytes: UnsafeRawBufferPointer
    private var facts: FileFacts

    // MARK: Nodes

    private struct Child { let field: String, kind: String, node: TSNode }

    private func children(_ node: TSNode) -> [Child] {
        var cursor = ts_tree_cursor_new(node), found: [Child] = []
        defer { ts_tree_cursor_delete(&cursor) }
        guard ts_tree_cursor_goto_first_child(&cursor) else { return [] }
        repeat {
            let child = ts_tree_cursor_current_node(&cursor)
            guard ts_node_is_named(child) else { continue }
            found.append(Child(field: ts_tree_cursor_current_field_name(&cursor).map { String(cString: $0) } ?? "", kind: Self.kind(child), node: child))
        } while ts_tree_cursor_goto_next_sibling(&cursor)
        return found
    }

    private static func kind(_ node: TSNode) -> String { String(cString: ts_node_type(node)) }

    private func text(_ node: TSNode) -> String {
        let start = Int(ts_node_start_byte(node)), end = Int(ts_node_end_byte(node))
        return String(decoding: bytes[start..<min(end, start + 200)], as: UTF8.self)
    }

    /// The end of the type: `Shop.Cart?` is a `Cart`. A list or a closure has no name.
    private func type(_ node: TSNode) -> String? {
        switch Self.kind(node) {
        case "user_type": return children(node).last { $0.kind == "type_identifier" }.map { text($0.node) }
        case "optional_type", "opaque_type", "existential_type", "type_annotation":
            return children(node).compactMap { type($0.node) }.first
        default: return nil
        }
    }

    /// The code without its spaces and comments. FNV-1a, which is the same in every launch.
    private func print(_ node: TSNode) -> String {
        var cursor = ts_tree_cursor_new(node), hash: UInt64 = 0xcbf29ce484222325
        defer { ts_tree_cursor_delete(&cursor) }
        func add(_ node: TSNode) {
            for byte in bytes[Int(ts_node_start_byte(node))..<Int(ts_node_end_byte(node))] { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
            hash = (hash ^ 0) &* 0x100000001b3
        }
        while true {
            let current = ts_tree_cursor_current_node(&cursor), kind = Self.kind(current), comment = kind.hasSuffix("comment")
            // Inside a text every space counts, and its pieces do not include them all.
            if kind.hasSuffix("string_literal") { add(current) }
            else if !comment, ts_tree_cursor_goto_first_child(&cursor) { continue }
            else if !comment { add(current) }
            while !ts_tree_cursor_goto_next_sibling(&cursor) {
                guard ts_tree_cursor_goto_parent(&cursor), !ts_node_eq(ts_tree_cursor_current_node(&cursor), node) else { return String(hash, radix: 16) }
            }
        }
    }

    // MARK: Declarations

    private mutating func declarations(_ node: TSNode, in container: Int?, _ depth: Int) {
        guard depth < Self.maxDepth else { facts.partial = true; return }
        for child in children(node) {
            switch child.kind {
            case "class_declaration", "protocol_declaration": type(child.node, depth)
            case "function_declaration", "init_declaration", "protocol_function_declaration", "deinit_declaration", "subscript_declaration":
                function(child, in: container)
            case "property_declaration": property(child.node, in: container)
            case "class_body", "protocol_body", "enum_class_body", "statements", "ERROR": declarations(child.node, in: container, depth + 1)
            default: if child.kind.hasPrefix("directive") || child.kind.contains("if_config") { declarations(child.node, in: container, depth + 1) }
            }
        }
    }

    private func symbol(_ name: String, _ kind: FileFacts.Symbol.Kind, _ node: TSNode, in container: Int?) -> FileFacts.Symbol {
        FileFacts.Symbol(name: name, kind: kind, container: container.map { facts.symbols[$0].name } ?? "",
                         line: Int(ts_node_start_point(node).row) + 1, end: Int(ts_node_end_point(node).row) + 1)
    }

    private mutating func type(_ node: TSNode, _ depth: Int) {
        let parts = children(node)
        guard let name = parts.first(where: { $0.field == "name" }).flatMap({ $0.kind == "user_type" ? type($0.node) : text($0.node) }) else { return }
        // An extension is another piece of the same type.
        var symbol = symbol(name, .type, node, in: nil)
        symbol.inherits = parts.filter { $0.kind == "inheritance_specifier" }.compactMap { children($0.node).compactMap { type($0.node) }.first }
        facts.symbols.append(symbol)
        let index = facts.symbols.count - 1
        for part in parts where part.field == "body" { declarations(part.node, in: index, depth + 1) }
    }

    private mutating func function(_ child: Child, in container: Int?) {
        let parts = children(child.node), parameters = parts.filter { $0.kind == "parameter" }
        var labels: [String] = [], locals: [String: [String]] = [:]
        for parameter in parameters {
            let pieces = children(parameter.node), inner = pieces.first { $0.field == "name" }.map { text($0.node) } ?? "_"
            labels.append(pieces.first { $0.field == "external_name" }.map { text($0.node) } ?? inner)
            locals[inner] = pieces.dropFirst().compactMap { type($0.node) }.first.map { [":" + $0] } ?? ["?"]
        }
        let own: String
        switch child.kind {
        case "init_declaration": own = "init"
        case "deinit_declaration": own = "deinit"
        case "subscript_declaration": own = "subscript"
        default: own = parts.first { $0.field == "name" }.map { text($0.node) } ?? "?"
        }
        let name = child.kind == "deinit_declaration" ? own : "\(own)(\(labels.map { $0 + ":" }.joined()))"
        var symbol = symbol(name, .function, child.node, in: container)
        symbol.returns = parts.filter { $0.field == "name" }.dropFirst(own == "init" || own == "subscript" ? 0 : 1).compactMap { type($0.node) }.first
        symbol.test = parts.first { $0.kind == "modifiers" }.map { children($0.node).contains { $0.kind == "attribute" && text($0.node).hasPrefix("@Test") } } ?? false
        symbol.promise = child.kind == "protocol_function_declaration"
        run(child.node, locals, &symbol)
        facts.symbols.append(symbol)
    }

    private mutating func property(_ node: TSNode, in container: Int?) {
        let parts = children(node)
        guard let name = parts.first(where: { $0.field == "name" }).map({ text($0.node) }) else { return }
        let declared = parts.first { $0.kind == "type_annotation" }.flatMap { type($0.node) }
        if parts.contains(where: { $0.field == "computed_value" }) {
            var symbol = symbol(name, .value, node, in: container)
            symbol.returns = declared
            run(node, [:], &symbol)
            facts.symbols.append(symbol)
        } else if let container {
            facts.symbols[container].fields[name] = declared.map { [":" + $0] } ?? parts.first { $0.field == "value" }.flatMap { chain($0.node) } ?? ["?"]
        }
    }

    // MARK: What runs

    private mutating func run(_ node: TSNode, _ locals: [String: [String]], _ symbol: inout FileFacts.Symbol) {
        symbol.print = print(node)
        symbol.locals = locals
        var seen = Set<[String]>()
        for child in children(node) where ["body", "computed_value", ""].contains(child.field) && !["modifiers", "parameter", "type_annotation"].contains(child.kind) {
            follow(child, &symbol, &seen, 0)
        }
    }

    private mutating func follow(_ child: Child, _ symbol: inout FileFacts.Symbol, _ seen: inout Set<[String]>, _ depth: Int) {
        guard depth < Self.maxDepth else { facts.partial = true; return }
        func use(_ chain: [String]?) { if let chain, chain != ["self"], seen.insert(chain).inserted { symbol.uses.append(chain) } }
        let parts = children(child.node)
        switch child.kind {
        case "comment", "multiline_comment", "value_argument_label", "type_annotation", "user_type", "pattern", "line_str_text", "modifiers", "type_arguments": return
        case "simple_identifier": use([text(child.node)]); return
        case "lambda_parameter", "parameter":
            if let name = parts.first(where: { $0.field == "name" }) { symbol.locals[text(name.node)] = parts.compactMap { type($0.node) }.first.map { [":" + $0] } ?? ["?"] }
            return
        case "property_declaration":
            if let name = parts.first(where: { $0.field == "name" }) {
                let declared = parts.first { $0.kind == "type_annotation" }.flatMap { type($0.node) }
                symbol.locals[text(name.node)] = declared.map { [":" + $0] } ?? parts.first { $0.field == "value" }.flatMap { chain($0.node) } ?? ["?"]
            }
        case "if_statement", "guard_statement", "while_statement":
            // if let cart = session.cart
            for (index, part) in parts.enumerated() where part.field == "bound_identifier" {
                let name = text(part.node)
                if index + 1 < parts.count, parts[index + 1].field == "condition", parts[index + 1].kind != "value_binding_pattern", let value = chain(parts[index + 1].node), value != [name] {
                    symbol.locals[name] = value
                }
            }
            for part in parts where part.field != "bound_identifier" { follow(part, &symbol, &seen, depth + 1) }
            return
        case "for_statement":
            for part in parts where part.field == "item" { for name in children(part.node) where name.kind == "simple_identifier" { symbol.locals[text(name.node)] = ["?"] } }
        case "call_expression", "navigation_expression":
            use(chain(child.node))
            // The rest of the chain has already been told, but what is given to each call has not.
            for part in parts {
                if part.kind == "simple_identifier" || part.kind == "navigation_suffix" { continue }
                if part.kind == "navigation_expression" { inside(part, &symbol, &seen, depth + 1) } else { follow(part, &symbol, &seen, depth + 1) }
            }
            return
        default: break
        }
        for part in parts { follow(part, &symbol, &seen, depth + 1) }
    }

    /// The beginning of a longer chain. Its calls count, and also the properties on the way.
    private mutating func inside(_ child: Child, _ symbol: inout FileFacts.Symbol, _ seen: inout Set<[String]>, _ depth: Int) {
        guard depth < Self.maxDepth else { facts.partial = true; return }
        for part in children(child.node) where part.kind != "navigation_suffix" {
            if part.kind == "navigation_expression" {
                if let chain = chain(part.node), seen.insert(chain).inserted { symbol.uses.append(chain) }
                inside(part, &symbol, &seen, depth + 1)
            } else if part.kind == "simple_identifier" {
                if seen.insert([text(part.node)]).inserted { symbol.uses.append([text(part.node)]) }
            } else { follow(part, &symbol, &seen, depth + 1) }
        }
    }

    /// The way to a value, if it can be told from the text.
    private func chain(_ node: TSNode, _ depth: Int = 0) -> [String]? {
        guard depth < 60 else { return nil }
        let parts = children(node)
        switch Self.kind(node) {
        case "simple_identifier": return [text(node)]
        case "self_expression": return ["self"]
        case "super_expression": return ["super"]
        case "await_expression", "try_expression", "postfix_expression":
            return parts.first { $0.field == "expr" || $0.field == "target" }.flatMap { chain($0.node, depth + 1) }
        case "navigation_expression":
            guard let target = parts.first(where: { $0.field == "target" }), let suffix = parts.first(where: { $0.kind == "navigation_suffix" }),
                  let name = children(suffix.node).first(where: { $0.kind == "simple_identifier" }) else { return nil }
            return (chain(target.node, depth + 1) ?? ["?"]) + [text(name.node)]
        case "call_expression":
            guard let first = parts.first, var way = chain(first.node, depth + 1), let last = way.last, !last.hasSuffix(")"), let suffix = parts.first(where: { $0.kind == "call_suffix" }) else { return nil }
            let given = children(suffix.node).first { $0.kind == "value_arguments" }.map { children($0.node) } ?? []
            let labels = given.filter { $0.kind == "value_argument" }.map { argument in
                (children(argument.node).first { $0.kind == "value_argument_label" }.map { text($0.node) } ?? "_") + ":"
            }
            way[way.count - 1] = "\(last)(\(labels.joined()))"
            return way
        default: return nil
        }
    }
}

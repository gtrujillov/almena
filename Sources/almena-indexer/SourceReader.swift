import CodeFacts
import Darwin
import Foundation
import TreeSitter
import TreeSitterPython
import TreeSitterSwift
import TreeSitterTSX
import TreeSitterTypeScript

enum SourceReader {
    /// Longer files are usually generated.
    private static let maxBytes = 1_000_000
    /// A file written to be slow must not stop the others.
    private static let maxMicroseconds: UInt64 = 3_000_000

    static func read(_ path: String, in root: String) -> FileFacts {
        guard let language = CodeLanguage(path: path), let data = contents(path, in: root), !data.isEmpty,
              let parser = ts_parser_new() else { return FileFacts(path: path, partial: true) }
        defer { ts_parser_delete(parser) }
        ts_parser_set_language(parser, grammar(language))
        ts_parser_set_timeout_micros(parser, maxMicroseconds)
        return data.withUnsafeBytes { bytes in
            let text = bytes.bindMemory(to: CChar.self)
            guard let tree = ts_parser_parse_string(parser, nil, text.baseAddress, UInt32(data.count)) else { return FileFacts(path: path, partial: true) }
            defer { ts_tree_delete(tree) }
            var facts = FileFacts(path: path, partial: ts_node_has_error(ts_tree_root_node(tree)))
            walk(tree, bytes, language, &facts)
            return facts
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

    private static func grammar(_ language: CodeLanguage) -> OpaquePointer {
        switch language {
        case .swift: return tree_sitter_swift()
        case .typescript: return tree_sitter_typescript()
        case .tsx: return tree_sitter_tsx()
        case .python: return tree_sitter_python()
        }
    }

    private static let types: Set = ["class_declaration", "protocol_declaration", "typealias_declaration", "interface_declaration", "type_alias_declaration",
                                     "enum_declaration", "abstract_class_declaration", "class_definition"]
    private static let functions: Set = ["function_declaration", "protocol_function_declaration", "generator_function_declaration", "method_definition",
                                         "function_definition"]

    private static func walk(_ tree: OpaquePointer, _ bytes: UnsafeRawBufferPointer, _ language: CodeLanguage, _ facts: inout FileFacts) {
        var cursor = ts_tree_cursor_new(ts_tree_root_node(tree))
        defer { ts_tree_cursor_delete(&cursor) }
        var containers: [(depth: Int, name: String)] = []
        var depth = 0
        while true {
            let node = ts_tree_cursor_current_node(&cursor)
            while let last = containers.last, last.depth >= depth { containers.removeLast() }
            if ts_node_is_named(node) {
                let kind = String(cString: ts_node_type(node))
                if let symbol = symbol(node, kind, bytes, language, in: containers.last?.name ?? "") {
                    if !isExtension(node, bytes) { facts.symbols.append(symbol) }
                    containers.append((depth, symbol.name))
                }
            }
            if ts_tree_cursor_goto_first_child(&cursor) { depth += 1; continue }
            while !ts_tree_cursor_goto_next_sibling(&cursor) {
                guard ts_tree_cursor_goto_parent(&cursor) else { return }
                depth -= 1
            }
        }
    }

    private static func symbol(_ node: TSNode, _ kind: String, _ bytes: UnsafeRawBufferPointer, _ language: CodeLanguage, in container: String) -> FileFacts.Symbol? {
        var kind = kind, body = field(node, "body"), name = field(node, "name")
        if kind == "variable_declarator" {
            // const save = () => { … }
            guard let value = field(node, "value"), ["arrow_function", "function_expression", "function"].contains(String(cString: ts_node_type(value))) else { return nil }
            kind = "function_declaration"
            body = field(value, "body")
        }
        let isType = types.contains(kind)
        guard isType || functions.contains(kind) || kind == "init_declaration" else { return nil }
        if kind == "init_declaration" { name = nil } else if name == nil { return nil }
        let start = Int(ts_node_start_byte(node)), end = body.map { Int(ts_node_start_byte($0)) } ?? Int(ts_node_end_byte(node))
        let signature = String(decoding: bytes[start..<max(start, min(end, start + 600))], as: UTF8.self)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return FileFacts.Symbol(name: name.map { text($0, bytes) } ?? "init", kind: isType ? .type : .function, container: container,
                                line: Int(ts_node_start_point(node).row) + 1, end: Int(ts_node_end_point(node).row) + 1,
                                signature: String(signature.prefix(300)))
    }

    /// Swift: an extension adds to a type, it does not declare it.
    private static func isExtension(_ node: TSNode, _ bytes: UnsafeRawBufferPointer) -> Bool {
        field(node, "declaration_kind").map { text($0, bytes) } == "extension"
    }

    private static func field(_ node: TSNode, _ name: String) -> TSNode? {
        let child = ts_node_child_by_field_name(node, name, UInt32(name.utf8.count))
        return ts_node_is_null(child) ? nil : child
    }

    private static func text(_ node: TSNode, _ bytes: UnsafeRawBufferPointer) -> String {
        let start = Int(ts_node_start_byte(node)), end = Int(ts_node_end_byte(node))
        return String(decoding: bytes[start..<min(end, start + 200)], as: UTF8.self)
    }
}

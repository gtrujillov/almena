import TreeSitter

/// The tree of a file and its text.
struct Syntax {
    let bytes: UnsafeRawBufferPointer

    struct Child { let field: String, kind: String, node: TSNode }

    func children(_ node: TSNode) -> [Child] {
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

    static func kind(_ node: TSNode) -> String { String(cString: ts_node_type(node)) }

    func text(_ node: TSNode) -> String {
        let start = Int(ts_node_start_byte(node)), end = Int(ts_node_end_byte(node))
        return String(decoding: bytes[start..<min(end, start + 200)], as: UTF8.self)
    }

    /// The code without its spaces and comments. FNV-1a, which is the same in every launch.
    func print(_ node: TSNode) -> String {
        var cursor = ts_tree_cursor_new(node), hash: UInt64 = 0xcbf29ce484222325
        defer { ts_tree_cursor_delete(&cursor) }
        func add(_ node: TSNode) {
            for byte in bytes[Int(ts_node_start_byte(node))..<Int(ts_node_end_byte(node))] { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
            hash = (hash ^ 0) &* 0x100000001b3
        }
        while true {
            let current = ts_tree_cursor_current_node(&cursor), kind = Self.kind(current), comment = kind.hasSuffix("comment")
            // Inside a text every space counts, and its pieces do not include them all.
            if kind.hasSuffix("string_literal") || kind == "string" || kind == "template_string" { add(current) }
            else if !comment, ts_tree_cursor_goto_first_child(&cursor) { continue }
            else if !comment { add(current) }
            while !ts_tree_cursor_goto_next_sibling(&cursor) {
                guard ts_tree_cursor_goto_parent(&cursor), !ts_node_eq(ts_tree_cursor_current_node(&cursor), node) else { return String(hash, radix: 16) }
                // In Python, where a block ends is also code.
                if Self.kind(ts_tree_cursor_current_node(&cursor)) == "block" { hash = (hash ^ 1) &* 0x100000001b3 }
            }
        }
    }
}

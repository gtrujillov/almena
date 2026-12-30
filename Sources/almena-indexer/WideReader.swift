import CodeFacts
import Foundation
import TreeSitter
import TreeSitterCPP
import TreeSitterCSharp
import TreeSitterGo
import TreeSitterJava
import TreeSitterKotlin
import TreeSitterPHP
import TreeSitterPython
import TreeSitterRuby
import TreeSitterRust
import TreeSitterTSX
import TreeSitterTypeScript

/// Reads the languages that are not Swift. They call the same things with other names, so one reader is enough:
/// types, what runs inside them, what each one uses and where it comes from.
struct WideReader {
    static func grammar(of language: SourceLanguage, _ path: String) -> OpaquePointer? {
        switch language {
        case .swift: nil
        // In TypeScript `<Cart>value` is a conversion, and in the others it is a component.
        case .script: ["ts", "mts", "cts"].contains((path as NSString).pathExtension.lowercased()) ? tree_sitter_typescript() : tree_sitter_tsx()
        case .python: tree_sitter_python()
        case .java: tree_sitter_java()
        case .kotlin: tree_sitter_kotlin()
        case .go: tree_sitter_go()
        case .rust: tree_sitter_rust()
        case .ruby: tree_sitter_ruby()
        case .csharp: tree_sitter_c_sharp()
        case .php: tree_sitter_php()
        case .c: tree_sitter_cpp()
        }
    }

    static func read(_ root: TSNode, _ path: String, _ language: SourceLanguage, _ syntax: Syntax) -> FileFacts {
        var reader = WideReader(language: language, syntax: syntax, facts: FileFacts(path: path, partial: ts_node_has_error(root)))
        reader.declarations(root, in: nil, 0)
        reader.beginning(root, path)
        return reader.facts
    }

    private typealias Child = Syntax.Child
    private typealias Symbol = FileFacts.Symbol
    private let language: SourceLanguage
    private let syntax: Syntax
    private var facts: FileFacts
    private var types: [String: Int] = [:]
    /// Inside a module of tests of Rust.
    private var testing = false

    private init(language: SourceLanguage, syntax: Syntax, facts: FileFacts) { self.language = language; self.syntax = syntax; self.facts = facts }

    private func children(_ node: TSNode) -> [Child] { syntax.children(node) }
    private func text(_ node: TSNode) -> String { syntax.text(node) }
    private func line(_ node: TSNode) -> Int { Int(ts_node_start_point(node).row) + 1 }
    private func lastLine(_ node: TSNode) -> Int { Int(ts_node_end_point(node).row) + 1 }

    // MARK: Kinds

    private static let typeKinds: Set = ["class_declaration", "abstract_class_declaration", "class", "class_definition", "interface_declaration", "record_declaration", "enum_declaration", "object_declaration",
                                         "struct_declaration", "trait_declaration", "struct_item", "enum_item", "trait_item", "impl_item", "type_spec", "class_specifier", "struct_specifier"]
    private static let functionKinds: Set = ["function_declaration", "generator_function_declaration", "method_definition", "method_signature", "abstract_method_signature", "function_definition", "method_declaration",
                                             "constructor_declaration", "compact_constructor_declaration", "secondary_constructor", "method_elem", "function_item", "function_signature_item", "method", "singleton_method"]
    private static let literalKinds: Set = ["arrow_function", "function_expression", "generator_function", "lambda", "lambda_expression", "lambda_literal", "anonymous_function", "func_literal", "closure_expression",
                                            "arrow_function_expression", "anonymous_method_expression"]
    private static let openKinds: Set = ["export_statement", "decorated_definition", "namespace_definition", "namespace_declaration", "file_scoped_namespace_declaration", "internal_module", "module", "mod_item",
                                         "declaration_list", "class_body", "interface_body", "enum_body", "enum_body_declarations", "enum_class_body", "body_statement", "statement_block", "type_declaration", "template_declaration", "linkage_specification",
                                         "preproc_ifdef", "preproc_if", "preproc_else", "field_declaration_list", "companion_object", "ERROR", "expression_statement", "lexical_declaration", "singleton_class"]
    private static let fieldKinds: Set = ["public_field_definition", "field_definition", "field_declaration", "property_declaration", "property_signature", "assignment", "variable_declaration"]
    private static let heritageKinds: Set = ["class_heritage", "superclass", "super_interfaces", "extends_interfaces", "extends_type_clause", "base_list", "base_clause", "class_interface_clause", "base_class_clause", "delegation_specifiers"]
    private static let parameterKinds: Set = ["formal_parameters", "parameters", "parameter_list", "function_value_parameters", "method_parameters", "block_parameters", "lambda_parameters", "closure_parameters", "class_parameters", "implicit_parameter"]
    private static let callKinds: Set = ["call_expression", "call", "invocation_expression", "method_invocation", "member_call_expression", "nullsafe_member_call_expression", "scoped_call_expression", "function_call_expression"]
    private static let creationKinds: Set = ["new_expression", "object_creation_expression", "composite_literal", "struct_expression"]
    private static let memberKinds: Set = ["member_expression", "attribute", "field_access", "selector_expression", "field_expression", "member_access_expression", "nullsafe_member_access_expression", "scoped_identifier",
                                           "qualified_identifier", "navigation_expression", "conditional_access_expression", "method_reference", "callable_reference"]
    private static let wrapperKinds: Set = ["await_expression", "await", "parenthesized_expression", "non_null_expression", "as_expression", "satisfies_expression", "try_expression", "reference_expression", "unary_expression",
                                            "pointer_expression", "expression_list", "argument"]
    private static let skipped: Set = ["type_annotation", "type_arguments", "type_parameters", "type_argument_list", "template_argument_list", "user_type", "named_type", "generic_type", "type_identifier", "modifiers", "attribute_list",
                                       "decorator", "marker_annotation", "annotation", "attribute_item", "import_statement", "import_from_statement", "import_declaration", "import", "use_declaration", "namespace_use_declaration", "using_directive", "preproc_include",
                                       "package_declaration", "package_header", "package_clause", "label_name", "string_fragment", "string_content"]
    private static let names: Set = ["identifier", "name", "property_identifier", "private_property_identifier", "field_identifier", "type_identifier", "constant", "variable_name", "simple_identifier", "shorthand_property_identifier_pattern"]
    /// The fields of a node that only give a name to something.
    private static let naming: Set = ["name", "key", "label", "alias", "pattern", "parameter", "type", "field", "property"]
    /// What is inside matters more than what wraps it.
    private static let wrappers: Set = ["Promise", "Arc", "Rc", "Box", "Option", "Optional", "Task", "ValueTask", "Result", "RefCell", "Mutex", "RwLock", "Readonly", "Partial", "shared_ptr", "unique_ptr", "weak_ptr", "Awaitable",
                                        "Annotated", "Final", "ClassVar", "Lazy", "Nullable", "Mono", "CompletableFuture", "Deferred", "ActionResult", "Provider"]

    // MARK: Words

    /// The end of a type as it is written: `*cart.Cart`, `Promise<Cart | null>` and `shop::Cart&` are a `Cart`. A list has no name.
    private func type(_ node: TSNode?) -> String? { node.flatMap { Self.type(written: text($0)) } }

    static func type(written: String) -> String? {
        var text = written.trimmingCharacters(in: CharacterSet(charactersIn: " \n\t:?&*!'\""))
        for word in ["->", "mut ", "const ", "dyn ", "impl ", "readonly ", "final ", "struct ", "class "] where text.hasPrefix(word) { text = String(text.dropFirst(word.count)).trimmingCharacters(in: CharacterSet(charactersIn: " &*?")) }
        guard !text.hasPrefix("["), !text.hasPrefix("("), !text.hasPrefix("{"), !text.hasSuffix("]") || text.first?.isUppercase == true && !text.hasSuffix("[]") else { return nil }
        let open = text.firstIndex { $0 == "<" || $0 == "[" }
        if open == nil, text.contains("|") {
            let sides = text.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !["null", "undefined", "None", "nil"].contains($0) }
            return sides.count == 1 ? type(written: sides[0]) : nil
        }
        let outer = String(text[..<(open ?? text.endIndex)]).components(separatedBy: CharacterSet(charactersIn: ".:\\")).last?.trimmingCharacters(in: CharacterSet(charactersIn: " *&?")) ?? ""
        if let open, wrappers.contains(outer) {
            // The first one, without cutting what is nested in it.
            var depth = 0, inner = ""
            for letter in text[text.index(after: open)...] {
                if "<[(".contains(letter) { depth += 1 }
                if ">])".contains(letter) { if depth == 0 { break }; depth -= 1 }
                if letter == ",", depth == 0 { break }
                inner.append(letter)
            }
            return type(written: inner)
        }
        guard let first = outer.first, first.isLetter || first == "_", outer.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "$" }), !["var", "auto", "val", "let", "void", "any", "unknown", "None"].contains(outer) else { return nil }
        return outer
    }

    private func word(_ node: TSNode) -> String {
        let word = text(node)
        return word.hasPrefix("$") && language == .php ? String(word.dropFirst()) : word
    }

    /// The only name of a simple pattern: `*x`, `x: Cart`, `$x`.
    private func name(_ node: TSNode?, _ depth: Int = 0) -> String? {
        guard let node, depth < 8 else { return nil }
        let kind = Syntax.kind(node)
        if Self.names.contains(kind) { return word(node) }
        guard kind.hasSuffix("declarator") || ["mut_pattern", "ref_pattern", "reference_pattern", "variable_declaration", "property_element", "expression_list", "splat_parameter", "keyword_parameter", "as_pattern_target", "literal_element"].contains(kind) else { return nil }
        let parts = children(node)
        return name((parts.first { $0.field == "declarator" || $0.field == "name" } ?? parts.first { Self.names.contains($0.kind) || $0.kind.hasSuffix("declarator") })?.node, depth + 1)
    }

    /// All the names in a pattern such as `{ a, b: [c] }`.
    private func names(_ node: TSNode, _ depth: Int = 0) -> [String] {
        guard depth < 12 else { return [] }
        if Self.names.contains(Syntax.kind(node)) { return [word(node)] }
        return children(node).filter { $0.field != "key" && $0.field != "type" && $0.field != "right" && $0.field != "value" || $0.kind.hasSuffix("pattern") || $0.kind == "identifier" && $0.field == "value" }.flatMap { names($0.node, depth + 1) }
    }

    // MARK: Declarations

    private mutating func declarations(_ node: TSNode, in container: String?, _ depth: Int) {
        guard depth < SourceReader.maxDepth else { facts.partial = true; return }
        let parts = children(node)
        for (index, child) in parts.enumerated() {
            if Self.typeKinds.contains(child.kind) { type(child, depth) }
            else if Self.functionKinds.contains(child.kind) { function(child.node, child.kind, in: container) }
            else if child.kind == "variable_declarator", language == .script { constant(child.node, in: container, depth) }
            else if child.kind == "assignment_expression", language == .script { given(child.node, depth) }
            else if child.kind == "block", language == .python, container != nil { declarations(child.node, in: container, depth + 1) }
            else if container != nil, Self.fieldKinds.contains(child.kind) { field(child, in: container!) }
            else if child.kind == "variable_declaration" { declarations(child.node, in: container, depth + 1) }
            else if Self.openKinds.contains(child.kind) {
                let was = testing
                if child.kind == "mod_item", index > 0, parts[index - 1].kind == "attribute_item", text(parts[index - 1].node).contains("test") { testing = true }
                declarations(child.node, in: container, depth + 1)
                testing = was
            } else { take(child) }
        }
    }

    private mutating func symbol(_ name: String, _ kind: Symbol.Kind, _ node: TSNode, in container: String?) -> Symbol {
        var symbol = Symbol(name: name, kind: kind, container: container ?? "", line: line(node), end: lastLine(node))
        symbol.test = testing
        return symbol
    }

    private mutating func type(_ child: Child, _ depth: Int) {
        let parts = children(child.node)
        var form = child.node
        let own: String?
        if child.kind == "impl_item" { own = type(parts.first { $0.field == "type" }?.node) }
        else { own = (parts.first { $0.field == "name" } ?? parts.first { $0.kind == "identifier" || $0.kind == "type_identifier" }).flatMap { Self.type(written: text($0.node)) } }
        guard let own else { return }
        if child.kind == "type_spec" {
            guard let shape = parts.first(where: { $0.field == "type" }), shape.kind == "struct_type" || shape.kind == "interface_type" else { return }
            form = shape.node
        }
        // `struct Cart;` only announces it, and `struct Cart c` uses it.
        if child.kind.hasSuffix("_specifier"), !parts.contains(where: { $0.field == "body" }) { return }
        var symbol = symbol(own, .type, child.node, in: nil)
        for part in parts where Self.heritageKinds.contains(part.kind) || part.field == "superclasses" { symbol.inherits += parents(part.node) }
        if let trait = parts.first(where: { $0.field == "trait" }), let name = type(trait.node) { symbol.inherits.append(name) }
        facts.symbols.append(symbol)
        types[own] = facts.symbols.count - 1
        // What is given when it is created: `class Checkout(val cart: Cart)`.
        for part in parts where part.kind == "primary_constructor" || Self.parameterKinds.contains(part.kind) {
            for (name, chain) in parameters(part.kind == "primary_constructor" ? children(part.node).first { $0.kind == "class_parameters" }?.node : part.node) { keep(name, chain, in: own) }
        }
        if child.kind == "type_spec" {
            for part in children(form) {
                if part.kind == "method_elem" { function(part.node, part.kind, in: own) }
                for field in part.kind == "field_declaration_list" ? children(part.node) : [] {
                    let pieces = children(field.node), kind = type(pieces.first { $0.field == "type" }?.node), names = pieces.filter { $0.field == "name" }
                    for name in names { keep(text(name.node), kind.map { [":" + $0] } ?? ["?"], in: own) }
                    // A type inside another one gives it all that it has.
                    if names.isEmpty, let kind { facts.symbols[types[own]!].inherits.append(kind) }
                }
            }
        } else {
            for part in parts where part.field == "body" || part.kind == "class_body" || part.kind == "enum_class_body" { declarations(part.node, in: own, depth + 1) }
        }
    }

    private func parents(_ node: TSNode, _ depth: Int = 0) -> [String] {
        guard depth < 8 else { return [] }
        return children(node).flatMap { child -> [String] in
            switch child.kind {
            case "type_arguments", "type_argument_list", "template_argument_list", "value_arguments", "arguments", "keyword_argument", "argument_list", "access_specifier": return []
            case "extends_clause", "implements_clause", "type_list", "delegation_specifier", "constructor_invocation", "explicit_delegation", "primary_constructor_base_type": return parents(child.node, depth + 1)
            default: return Self.type(written: text(child.node)).map { [$0] } ?? []
            }
        }
    }

    private mutating func keep(_ name: String, _ chain: [String], in container: String) {
        guard let index = types[container] else { return }
        if facts.symbols[index].fields[name] == nil || facts.symbols[index].fields[name] == ["?"] { facts.symbols[index].fields[name] = chain }
    }

    private func isFunction(_ node: TSNode) -> Bool { Self.literalKinds.contains(Syntax.kind(node)) }

    /// `const pay = () => {}`, `const cart = { total() {} }`, `const View = memo(() => {})` and `const cart = require("./cart")`.
    private mutating func constant(_ node: TSNode, in container: String?, _ depth: Int) {
        let parts = children(node)
        guard let target = parts.first(where: { $0.field == "name" }), let value = parts.first(where: { $0.field == "value" }) else { return }
        let own = name(target.node)
        if value.kind == "call_expression" {
            let pieces = children(value.node), given = pieces.first { $0.field == "arguments" }.map { children($0.node) } ?? []
            if pieces.first.map({ text($0.node) }) == "require", let source = given.first {
                for name in names(target.node) { facts.imports[name] = [Self.bare(text(source.node)), name] }
            } else if let own, let inner = given.first, isFunction(inner.node) { function(inner.node, "arrow_function", in: container, named: own, whole: node) }
            return
        }
        guard let own else { return }
        if isFunction(value.node) { function(value.node, value.kind, in: container, named: own, whole: node); return }
        if value.kind == "class" { type(value, depth); return }
        guard value.kind == "object", container == nil else { return }
        let members = children(value.node).filter { $0.kind == "method_definition" || $0.kind == "pair" && children($0.node).contains { $0.field == "value" && isFunction($0.node) } }
        guard !members.isEmpty else { return }
        facts.symbols.append(symbol(own, .type, node, in: nil))
        types[own] = facts.symbols.count - 1
        for member in members {
            if member.kind == "method_definition" { function(member.node, member.kind, in: own); continue }
            let pieces = children(member.node)
            if let key = pieces.first(where: { $0.field == "key" }), let value = pieces.first(where: { $0.field == "value" }) { function(value.node, value.kind, in: own, named: Self.bare(text(key.node)), whole: member.node) }
        }
    }

    /// `exports.pay = () => {}`, `module.exports = { pay() {} }` and `Cart.prototype.total = function () {}`.
    private mutating func given(_ node: TSNode, _ depth: Int) {
        let parts = children(node)
        guard let left = parts.first(where: { $0.field == "left" }), let right = parts.first(where: { $0.field == "right" }), left.kind == "member_expression" else { return }
        let way = text(left.node).components(separatedBy: "."), out = way[0] == "exports" || way.prefix(2) == ["module", "exports"]
        if isFunction(right.node), let own = way.last, own != "exports" {
            function(right.node, right.kind, in: out ? nil : way.first { $0 != "prototype" && $0.first?.isUppercase == true && $0 != own }, named: own, whole: node)
        } else if out, right.kind == "class" { type(right, depth) }
        else if out, right.kind == "object" {
            for member in children(right.node) {
                if member.kind == "method_definition" { function(member.node, member.kind, in: nil); continue }
                let pieces = children(member.node)
                if member.kind == "pair", let key = pieces.first(where: { $0.field == "key" }), let value = pieces.first(where: { $0.field == "value" }), isFunction(value.node) {
                    function(value.node, value.kind, in: nil, named: Self.bare(text(key.node)), whole: member.node)
                }
            }
        }
    }

    private mutating func function(_ node: TSNode, _ kind: String, in container: String?, named: String? = nil, whole: TSNode? = nil) {
        var parts = children(node), container = container
        var own = named ?? parts.first { $0.field == "name" }.map { word($0.node) }, locals: [String: [String]] = [:], given: [(String, [String])] = []
        var returns = type(parts.first { ["return_type", "result", "returns"].contains($0.field) }?.node)
        if language == .java || language == .c { returns = type(parts.first { $0.field == "type" }?.node) }
        if language == .kotlin { returns = type(parts.first { $0.kind == "user_type" || $0.kind == "nullable_type" }?.node) }
        if language == .c {
            // `Cart *Shop::find(int id)`: the name is inside of what declares it.
            var inner = parts.first { $0.field == "declarator" }
            while let next = inner, next.kind != "function_declarator" { inner = children(next.node).first { $0.field == "declarator" || $0.kind == "function_declarator" } }
            guard let inner else { return }
            let pieces = children(inner.node)
            guard let target = pieces.first(where: { $0.field == "declarator" }) else { return }
            let way = text(target.node).components(separatedBy: "::")
            own = way.last
            if way.count > 1, let owner = Self.type(written: way[way.count - 2]), types[owner] != nil || owner.first?.isUppercase == true { container = owner }
            parts += pieces.filter { $0.field == "parameters" }
        }
        if language == .go, let receiver = parts.first(where: { $0.field == "receiver" }), let first = parameters(receiver.node).first {
            container = first.1.first.map { String($0.dropFirst()) }
            locals[first.0] = ["self"]
        }
        if kind.hasSuffix("constructor_declaration") || kind == "secondary_constructor" { own = own ?? container }
        guard let own, !own.isEmpty else { return }
        for part in parts where part.field != "receiver" && Self.parameterKinds.contains(part.kind) || part.field == "parameter" { given += parameters(part.node) }
        for (name, chain) in given { locals[name] = chain }
        let made = container != nil && (["constructor", "__init__", "initialize", "__construct"].contains(own) || kind.contains("constructor") || language == .c && own == container)
        let getter = language == .script && kind == "method_definition" && text(node).hasPrefix("get ")
        var symbol = symbol(made ? "init()" : getter ? own : own + "()", getter ? .value : .function, whole ?? node, in: container)
        if made { symbol.shown = own }
        symbol.returns = returns
        let body = parts.contains { $0.field == "body" || $0.kind == "function_body" || $0.kind == "block" }
        symbol.promise = !body && container != nil && !Self.literalKinds.contains(kind)
        // Without a body and without a type, it is only an announcement.
        if !body, container == nil { return }
        if let container {
            for part in parts where Self.parameterKinds.contains(part.kind) {
                for piece in children(part.node) where piece.kind == "property_promotion_parameter" || made && children(piece.node).contains(where: { $0.kind == "accessibility_modifier" }) {
                    for (name, chain) in parameter(piece) { keep(name, chain, in: container) }
                }
            }
        }
        symbol.locals = locals
        symbol.print = syntax.print(whole ?? node)
        var walk = Walk(symbol: symbol)
        for part in parts where !Self.parameterKinds.contains(part.kind) && !Self.skipped.contains(part.kind) && !["name", "parameter", "return_type", "result", "returns", "type", "declarator", "receiver"].contains(part.field) && part.kind != "nullable_type"
            && !(language == .kotlin && part.kind == "identifier") { follow(part, &walk, 0) }
        let composable = language == .kotlin && parts.first { $0.kind == "modifiers" }.map { text($0.node).contains("@Composable") } == true
        walk.symbol.view = composable || walk.drawn && own.first?.isUppercase == true && (container == nil || own == "render")
        facts.symbols.append(walk.symbol)
    }

    // MARK: Values

    private func parameters(_ node: TSNode?) -> [(String, [String])] {
        guard let node else { return [] }
        if Self.names.contains(Syntax.kind(node)) { return [(word(node), ["?"])] }
        return children(node).flatMap(parameter)
    }

    private func parameter(_ child: Child) -> [(String, [String])] {
        if Self.names.contains(child.kind) { return [(word(child.node), ["?"])] }
        let parts = children(child.node)
        if child.kind == "self_parameter" || Self.skipped.contains(child.kind) { return [] }
        let declared = type((parts.first { $0.field == "type" } ?? parts.first { ["user_type", "nullable_type"].contains($0.kind) })?.node).map { [":" + $0] } ?? ["?"]
        // Go: `func pay(a, b int)`.
        if language == .go { return parts.filter { $0.field == "name" }.map { (text($0.node), declared) } }
        guard let target = parts.first(where: { ["name", "pattern", "declarator"].contains($0.field) }) ?? parts.first(where: { Self.names.contains($0.kind) }) ?? parts.first(where: { $0.kind == "variable_declaration" }) else { return [] }
        if let name = name(target.node) { return [(name, declared)] }
        return names(target.node).map { ($0, ["?"]) }
    }

    /// What a declaration or an assignment gives a value to. A name with a dot is a property of its own type.
    private func bindings(_ child: Child, _ declared: [String]? = nil) -> [(name: String, own: Bool, chain: [String])] {
        let parts = children(child.node)
        func given(_ part: Child?) -> [String]? { part.flatMap { chain($0.node) } }
        let written = type((parts.first { $0.field == "type" } ?? parts.first { $0.kind == "type_annotation" })?.node).map { [":" + $0] } ?? declared
        switch child.kind {
        case "variable_declarator", "public_field_definition", "field_definition", "property_signature", "property_element", "init_declarator", "let_declaration", "named_expression", "const_item", "static_item":
            guard let target = parts.first(where: { ["name", "pattern", "declarator"].contains($0.field) }) ?? parts.first(where: { Self.names.contains($0.kind) }) else { return [] }
            let value = parts.first { $0.field == "value" } ?? parts.last { $0.field == "" && !Self.names.contains($0.kind) || language == .csharp && $0.field == "" }
            guard let name = name(target.node) else { return names(target.node).map { ($0, false, ["?"]) } }
            return [(name, false, written ?? given(value) ?? ["?"])]
        case "local_variable_declaration", "field_declaration", "variable_declaration", "declaration", "local_declaration_statement", "lexical_declaration":
            return parts.flatMap { part -> [(name: String, own: Bool, chain: [String])] in
                if ["variable_declarator", "init_declarator", "variable_declaration"].contains(part.kind) { return bindings(part, written) }
                // C++: `Cart *cart;`, but not `int pay();`. Rust: `cart: Cart`.
                guard part.field == "declarator" || part.field == "name", part.kind != "function_declarator", let name = name(part.node) else { return [] }
                return [(name, false, written ?? ["?"])]
            }
        case "property_declaration":
            if language == .kotlin {
                guard let target = parts.firstIndex(where: { $0.kind == "variable_declaration" }) else { return [] }
                let pieces = children(parts[target].node), kind = type(pieces.first { $0.kind.hasSuffix("type") }?.node).map { [":" + $0] }
                let value = parts[(target + 1)...].first { !["getter", "setter", "property_delegate", "type_constraints"].contains($0.kind) }
                return pieces.first { $0.kind == "identifier" }.map { [(text($0.node), false, kind ?? given(value) ?? ["?"])] } ?? []
            }
            if let own = parts.first(where: { $0.field == "name" }) { return [(word(own.node), false, written ?? ["?"])] }
            return parts.filter { $0.kind == "property_element" }.flatMap { bindings($0, written) }
        case "assignment", "assignment_expression", "short_var_declaration", "var_spec", "assignment_statement":
            let left = parts.filter { $0.field == "left" || child.kind == "var_spec" && $0.field == "name" }, right = parts.first { $0.field == "right" || $0.field == "value" }
            let targets = left.flatMap { $0.kind == "expression_list" ? children($0.node) : [$0] }, values = right.map { $0.kind == "expression_list" ? children($0.node) : [$0] } ?? []
            return targets.enumerated().flatMap { index, target -> [(name: String, own: Bool, chain: [String])] in
                let value = written ?? (values.count == targets.count ? given(values[index]) : nil) ?? ["?"]
                if target.kind == "instance_variable" { return [(String(text(target.node).dropFirst()), true, value)] }
                if Self.memberKinds.contains(target.kind) { return chain(target.node).flatMap { $0.count == 2 && $0[0] == "self" ? [($0[1], true, value)] : nil } ?? [] }
                return names(target.node).map { ($0, false, names(target.node).count == 1 ? value : ["?"]) }
            }
        default: return []
        }
    }

    private mutating func field(_ child: Child, in container: String) {
        let parts = children(child.node)
        if let value = parts.first(where: { $0.field == "value" }), isFunction(value.node), let own = parts.first(where: { $0.field == "name" || $0.field == "property" }) {
            function(value.node, value.kind, in: container, named: text(own.node), whole: child.node)
            return
        }
        for (name, _, chain) in bindings(child) { keep(name, chain, in: container) }
        // A property that runs code each time.
        let code = parts.filter { $0.kind == "getter" || $0.kind == "setter" || $0.kind == "accessor_list" && text($0.node).contains(where: { $0 == "=" || $0 == "(" }) || $0.kind == "arrow_expression_clause" }
        guard language == .kotlin || language == .csharp, !code.isEmpty, let name = bindings(child).first?.name else { return }
        var symbol = symbol(name, .value, child.node, in: container)
        symbol.returns = type((parts.first { $0.field == "type" } ?? parts.first { $0.kind == "variable_declaration" }.flatMap { children($0.node).first { $0.kind.hasSuffix("type") } })?.node)
        symbol.print = syntax.print(child.node)
        var walk = Walk(symbol: symbol)
        for part in code { follow(part, &walk, 0) }
        facts.symbols.append(walk.symbol)
    }

    /// The way to a value, if it can be told from the text.
    private func chain(_ node: TSNode, _ depth: Int = 0) -> [String]? {
        guard depth < 60 else { return nil }
        let kind = Syntax.kind(node)
        switch kind {
        case "this", "this_expression", "self": return ["self"]
        case "super", "base", "base_expression", "super_expression": return ["super"]
        case "instance_variable": return ["self", String(text(node).dropFirst())]
        case "relative_scope": return [text(node) == "parent" ? "super" : "self"]
        case "namespace_identifier", "package_identifier", "crate", "metavariable": return [text(node)]
        case "generic_name", "template_function", "template_method", "generic_function":
            return children(node).first.flatMap { chain($0.node, depth + 1) }
        default: break
        }
        if Self.names.contains(kind) {
            let word = word(node)
            return [["this", "self", "Self", "static"].contains(word) ? "self" : word]
        }
        let parts = children(node)
        if Self.wrapperKinds.contains(kind) { return parts.first { $0.kind != "comment" }.flatMap { chain($0.node, depth + 1) } }
        if kind == "implicit_object_creation_expression" { return nil }
        if Self.creationKinds.contains(kind) {
            guard let made = parts.first(where: { ["constructor", "type", "name"].contains($0.field) }) ?? parts.first(where: { Self.names.contains($0.kind) || $0.kind == "qualified_name" }) else { return nil }
            if ["slice_type", "map_type", "array_type"].contains(made.kind) { return nil }
            return Self.type(written: text(made.node)).map { [$0 + "()"] }
        }
        if Self.memberKinds.contains(kind) {
            guard let (object, own) = member(node, parts) else { return nil }
            let last = own.map { chain($0.node, depth + 1)?.last ?? text($0.node) } ?? ""
            guard let object else { return ["?", last] }
            // C#: in `this.x`, the word is not a piece of the tree.
            let called = kind == "conditional_access_expression" && parts.last?.kind == "invocation_expression"
            return (chain(object.node, depth + 1) ?? ["?"]) + [called ? last + "()" : last]
        }
        guard Self.callKinds.contains(kind) else { return nil }
        // Ruby creates with a call, as any other.
        if kind == "call", language == .ruby {
            guard let method = parts.first(where: { $0.field == "method" }) else { return nil }
            let own = text(method.node), receiver = parts.first { $0.field == "receiver" }
            guard let receiver else { return [own + "()"] }
            let way = chain(receiver.node, depth + 1) ?? ["?"]
            if own == "new", receiver.kind == "constant" || receiver.kind == "scope_resolution" { return Self.type(written: text(receiver.node)).map { [$0 + "()"] } }
            return way + [own + "()"]
        }
        if let (object, own) = member(node, parts), kind != "call_expression", kind != "invocation_expression", kind != "function_call_expression", kind != "call" {
            guard let own else { return nil }
            let last = text(own.node) + "()"
            return object.map { (chain($0.node, depth + 1) ?? ["?"]) + [last] } ?? [last]
        }
        guard let called = parts.first(where: { $0.field == "function" }) ?? parts.first, var way = chain(called.node, depth + 1), let last = way.last, !last.hasSuffix(")") else { return nil }
        way[way.count - 1] = last + "()"
        return way
    }

    /// Whose it is, and what.
    private func member(_ node: TSNode, _ parts: [Child]) -> (Child?, Child?)? {
        let kind = Syntax.kind(node)
        if kind == "navigation_expression" || kind == "callable_reference" { return parts.count > 1 ? (parts[0], parts[parts.count - 1]) : (nil, parts.first) }
        if kind == "conditional_access_expression" {
            guard let object = parts.first(where: { $0.field == "condition" }) ?? parts.first, let rest = parts.last else { return nil }
            let inner = rest.kind == "invocation_expression" ? children(rest.node).first : rest
            return (object, inner.flatMap { children($0.node).first { $0.field == "name" } })
        }
        let object = parts.first { ["object", "operand", "value", "argument", "expression", "path", "scope"].contains($0.field) }
        return (object, parts.last { ["property", "attribute", "field", "name"].contains($0.field) })
    }

    // MARK: What runs

    private struct Walk {
        var symbol: Symbol
        var seen = Set<[String]>()
        /// It has a piece of a screen written in it.
        var drawn = false

        mutating func use(_ chain: [String]?) {
            guard let chain, chain != ["self"], chain != ["super"], chain.last?.isEmpty == false, seen.insert(chain).inserted else { return }
            symbol.uses.append(chain)
        }
    }

    private mutating func bind(_ child: Child, _ walk: inout Walk) {
        for (name, own, chain) in bindings(child) {
            // `self.cart = cart`: it is what the parameter is.
            let known = chain.count == 1 ? walk.symbol.locals[chain[0]] ?? chain : chain
            if own { if !walk.symbol.container.isEmpty { keep(name, known, in: walk.symbol.container) } }
            else if child.kind == "assignment_expression" && language != .php {
                // C# and Java can leave the `this` out.
                if walk.symbol.locals[name] == nil, !walk.symbol.container.isEmpty, known != ["?"], let index = types[walk.symbol.container], facts.symbols[index].fields[name] != nil { keep(name, known, in: walk.symbol.container) }
            } else if chain != [name] { walk.symbol.locals[name] = known == [name] ? ["?"] : chain }
        }
    }

    private mutating func follow(_ child: Child, _ walk: inout Walk, _ depth: Int) {
        guard depth < SourceReader.maxDepth else { facts.partial = true; return }
        let kind = child.kind
        if kind.hasSuffix("comment") || Self.skipped.contains(kind) { return }
        if kind == "identifier" || kind == "shorthand_property_identifier" {
            if !Self.naming.contains(child.field) { walk.use([text(child.node)]) }
            return
        }
        let parts = children(child.node)
        if language == .script, kind == "variable_declarator", let value = parts.first(where: { $0.field == "value" }), value.kind == "call_expression", text(value.node).hasPrefix("require(") {
            constant(child.node, in: nil, depth)
            return
        }
        switch kind {
        case "jsx_opening_element", "jsx_self_closing_element":
            walk.drawn = true
            if let name = parts.first(where: { $0.field == "name" }), var way = chain(name.node), let last = way.last, last.first?.isUppercase == true || way.count > 1 {
                way[way.count - 1] = last + "()"
                walk.use(way)
            }
            for part in parts where part.field != "name" { follow(part, &walk, depth + 1) }
            return
        case "jsx_closing_element": return
        case "for_in_statement", "for_statement", "enhanced_for_statement", "for_expression", "foreach_statement", "for_range_loop", "for_in_clause", "catch_clause", "with_item", "range_clause", "for":
            for part in parts where ["left", "pattern", "name", "parameter", "alias", "declarator"].contains(part.field) || part.kind == "variable_declaration" { for name in names(part.node) { walk.symbol.locals[name] = ["?"] } }
            for part in parts where !["left", "pattern", "name", "parameter", "declarator", "type"].contains(part.field) { follow(part, &walk, depth + 1) }
            return
        case "variable_declarator", "init_declarator", "let_declaration", "named_expression", "local_variable_declaration", "variable_declaration", "declaration", "property_declaration", "short_var_declaration", "var_spec",
             "assignment", "assignment_expression", "assignment_statement":
            // Kotlin and C++ can have a type inside: what is given to it goes on below.
            bind(child, &walk)
            for part in parts where !["name", "pattern", "type"].contains(part.field) && !(part.field == "declarator" && Self.names.contains(part.kind)) && !(language == .kotlin && part.kind == "variable_declaration") {
                if part.field == "left" {
                    // `self.cart.total = 1` uses the cart.
                    if Self.memberKinds.contains(part.kind), let object = member(part.node, children(part.node))?.0 { follow(object, &walk, depth + 1) }
                } else { follow(part, &walk, depth + 1) }
            }
            return
        case "token_tree":
            // Rust does not say what is inside a macro, but a name before a parenthesis is a call.
            for (index, part) in parts.enumerated() {
                guard part.kind == "identifier" else { follow(part, &walk, depth + 1); continue }
                let start = Int(ts_node_start_byte(part.node)), next = index + 1 < parts.count ? parts[index + 1] : nil
                let call = next?.kind == "token_tree" && ts_node_start_byte(next!.node) == ts_node_end_byte(part.node) && syntax.bytes[Int(ts_node_start_byte(next!.node))] == 40
                let loose = start == 0 || syntax.bytes[start - 1] != 46 && syntax.bytes[start - 1] != 58
                if call { walk.use((loose ? [] : ["?"]) + [text(part.node) + "()"]) } else if loose { walk.use([text(part.node)]) }
            }
            return
        case "array_creation_expression" where parts.count == 2:
            // Laravel says which function answers with its name: `[Checkout::class, 'pay']`.
            let pieces = parts.map { children($0.node).first }
            if let owner = pieces[0], owner.kind == "class_constant_access_expression", let own = pieces[1], own.kind == "string", let kind = children(owner.node).first {
                walk.use([Self.type(written: text(kind.node)) ?? "?", Self.bare(text(own.node)) + "()"])
                return
            }
            for part in parts { follow(part, &walk, depth + 1) }
            return
        case "block" where language == .ruby, "do_block":
            for part in parts where part.field == "parameters" { for (name, chain) in parameters(part.node) { walk.symbol.locals[name] = chain } }
            for part in parts where part.field != "parameters" { follow(part, &walk, depth + 1) }
            return
        default: break
        }
        if Self.literalKinds.contains(kind) || Self.functionKinds.contains(kind) {
            // It runs inside of this one, so it is a part of it.
            if let own = parts.first(where: { $0.field == "name" }), kind != "call" { walk.symbol.locals[text(own.node)] = ["?"] }
            for part in parts where Self.parameterKinds.contains(part.kind) || part.field == "parameter" { for (name, chain) in parameters(part.node) { walk.symbol.locals[name] = chain } }
            for part in parts where !Self.parameterKinds.contains(part.kind) && !["name", "parameter", "return_type", "type"].contains(part.field) { follow(part, &walk, depth + 1) }
            return
        }
        let call = Self.callKinds.contains(kind), whole = Self.memberKinds.contains(kind)
        if call || whole || Self.creationKinds.contains(kind) {
            walk.use(chain(child.node))
            let owner = member(child.node, parts)
            for part in parts {
                if ["constructor", "type", "property", "attribute", "method", "name", "field", "path", "scope"].contains(part.field) { continue }
                if call, part.field == "function" || part.field == "" && ts_node_eq(part.node, parts[0].node) && !part.kind.hasSuffix("arguments") && kind != "call" {
                    // Its name has already been told. Whose it is has not.
                    if Self.names.contains(part.kind) || part.kind == "generic_name" || part.kind == "member_binding_expression" { continue }
                    if Self.memberKinds.contains(part.kind), let object = member(part.node, children(part.node))?.0 { follow(Child(field: "", kind: object.kind, node: object.node), &walk, depth + 1); continue }
                }
                if whole, kind == "navigation_expression", let own = owner?.1, ts_node_eq(own.node, part.node) { continue }
                follow(Child(field: "", kind: part.kind, node: part.node), &walk, depth + 1)
            }
            return
        }
        for part in parts { follow(part, &walk, depth + 1) }
    }

    /// What a file does by itself when it opens: the addresses of a server, or a script.
    private mutating func beginning(_ root: TSNode, _ path: String) {
        let name = (path as NSString).lastPathComponent
        var first = Int.max, last = 0, prints: [String] = []
        var walk = Walk(symbol: Symbol(name: name, kind: .value, container: "", line: 1, end: 1))
        func loose(_ node: TSNode, _ depth: Int) -> [Child] {
            children(node).flatMap { child -> [Child] in
                if Self.typeKinds.contains(child.kind) || Self.functionKinds.contains(child.kind) || Self.skipped.contains(child.kind) || child.kind.hasSuffix("comment") { return [] }
                if ["export_statement", "decorated_definition", "namespace_definition", "statement_block", "declaration_list", "body_statement", "php_tag"].contains(child.kind) || child.kind == "module" { return depth < 6 ? loose(child.node, depth + 1) : [] }
                return [child]
            }
        }
        guard ![.java, .csharp, .go, .rust, .c].contains(language) else { return }
        for child in loose(root, 0) {
            // What has already been told as a function is not told again.
            let told = ["lexical_declaration", "variable_declaration"].contains(child.kind) && children(child.node).allSatisfy { part in facts.symbols.contains { $0.line == line(part.node) && $0.end == lastLine(part.node) && $0.container.isEmpty } }
            if told || child.kind == "property_declaration" { continue }
            // Giving something to other files does not use it.
            if language == .script, let given = children(child.node).first, given.kind == "assignment_expression", let left = children(given.node).first, text(left.node).hasPrefix("module.exports") || text(left.node).hasPrefix("exports.") || text(left.node).contains(".prototype.") { continue }
            let before = walk.symbol.uses.count
            follow(child, &walk, 0)
            guard walk.symbol.uses.count > before else { continue }
            first = min(first, line(child.node))
            last = max(last, lastLine(child.node))
            prints.append(syntax.print(child.node))
        }
        guard last > 0, walk.symbol.uses.contains(where: { $0.last?.hasSuffix(")") == true }) else { return }
        walk.symbol.line = first
        walk.symbol.end = last
        walk.symbol.print = prints.joined(separator: " ")
        facts.symbols.append(walk.symbol)
    }

    // MARK: Imports

    private static func bare(_ text: String) -> String { text.trimmingCharacters(in: CharacterSet(charactersIn: "\"'`<> ")) }

    private mutating func take(_ child: Child) {
        let parts = children(child.node)
        switch child.kind {
        case "import_statement" where language == .script:
            guard let source = parts.first(where: { $0.field == "source" }).map({ Self.bare(text($0.node)) }) else { return }
            for clause in parts where clause.kind == "import_clause" {
                for piece in children(clause.node) {
                    switch piece.kind {
                    case "identifier": facts.imports[text(piece.node)] = [source, text(piece.node)]
                    case "namespace_import": children(piece.node).first.map { facts.imports[text($0.node)] = [source, "*"] }
                    default:
                        for item in children(piece.node) {
                            let names = children(item.node)
                            guard let own = names.first(where: { $0.field == "name" }).map({ text($0.node) }) else { continue }
                            facts.imports[names.first { $0.field == "alias" }.map { text($0.node) } ?? own] = [source, own]
                        }
                    }
                }
            }
        case "import_from_statement", "import_statement":
            let source = parts.first { $0.field == "module_name" }.map { text($0.node) }
            for item in parts where item.field == "name" {
                let pieces = children(item.node), own = item.kind == "aliased_import" ? pieces.first.map { text($0.node) } ?? "" : text(item.node)
                let here = item.kind == "aliased_import" ? pieces.last.map { text($0.node) } ?? own : own
                // `import a.b` is used as `a.b`, and what counts is its end.
                if let source { facts.imports[here] = [source, own] } else { facts.imports[here.components(separatedBy: ".").last!] = [own, "*"] }
            }
        case "import_declaration" where language == .go:
            for spec in parts.flatMap({ $0.kind == "import_spec_list" ? children($0.node) : [$0] }) {
                let pieces = children(spec.node)
                guard let source = pieces.first(where: { $0.field == "path" }).map({ Self.bare(text($0.node)) }) else { continue }
                facts.imports[pieces.first { $0.field == "name" }.map { text($0.node) } ?? source.components(separatedBy: "/").last!] = [source, "*"]
            }
        case "use_declaration":
            for (name, way) in parts.flatMap({ used($0.node, []) }) { facts.imports[name] = [way.dropLast().joined(separator: "/"), way.last ?? name] }
        default: break
        }
    }

    /// `use crate::cart::{Cart, total as t}` is two.
    private func used(_ node: TSNode, _ before: [String], _ depth: Int = 0) -> [(String, [String])] {
        guard depth < 12 else { return [] }
        let parts = children(node)
        func way(_ node: TSNode) -> [String] { before + text(node).components(separatedBy: "::") }
        switch Syntax.kind(node) {
        case "scoped_use_list":
            let path = parts.first { $0.field == "path" }.map { way($0.node) } ?? before
            return parts.first { $0.field == "list" }.map { children($0.node).flatMap { used($0.node, path, depth + 1) } } ?? []
        case "use_list": return parts.flatMap { used($0.node, before, depth + 1) }
        case "use_as_clause":
            guard let path = parts.first, let alias = parts.last else { return [] }
            return [(text(alias.node), way(path.node))]
        case "identifier", "scoped_identifier": return way(node).last.map { [($0, way(node))] } ?? []
        default: return []
        }
    }
}

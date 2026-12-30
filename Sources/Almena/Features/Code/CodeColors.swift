import Foundation

/// What each piece of the code is, to give it its color. It reads only the text, line by line, so it also works with half a file.
enum CodeToken: CaseIterable { case keyword, string, number, comment, type, call, declaration, attribute }

struct CodeSpan: Equatable {
    /// In UTF-16, as the text views of the Mac count.
    let range: NSRange
    let token: CodeToken
}

struct CodeLanguage: Equatable {
    var words: Set<String> = []
    /// The name after them is being declared.
    var declares: Set<String> = []
    var line: [String] = ["//"]
    var block: (open: String, close: String)? = ("/*", "*/")
    var nests = false
    var quotes = "\""
    /// Three in a row go on for several lines.
    var triple = ""
    /// Go on for several lines by themselves.
    var long = ""
    /// `\(…)` and `${…}` are code inside a text.
    var holes: String?
    var raw = false
    var types = true
    /// `#if`, `#include`.
    var directives = false
    var dollar = false
    var keys = false
    /// Words that can also be the name of a parameter: `for:`, `in folder:`.
    var labels: Set<String> = []

    static func == (one: Self, two: Self) -> Bool { one.words == two.words && one.line == two.line && one.quotes == two.quotes && one.keys == two.keys }

    /// By the end of its path, or by the name that goes with a piece of code in a message.
    static func of(_ path: String) -> CodeLanguage? {
        let name = (path as NSString).lastPathComponent.lowercased(), end = (name as NSString).pathExtension
        switch end.isEmpty ? name : end {
        case "swift", "swiftinterface": return swift
        case "js", "jsx", "ts", "tsx", "mjs", "cjs", "mts", "cts", "javascript", "typescript", "vue", "svelte": return script
        case "py", "pyi", "python": return python
        case "c", "h", "m", "mm", "cc", "cpp", "cxx", "hpp", "hh", "objc", "objective-c", "c++", "metal": return c
        case "java", "kt", "kts", "kotlin", "cs", "csharp", "dart", "scala", "groovy", "gradle": return java
        case "go", "golang": return go
        case "rs", "rust": return rust
        case "rb", "ruby", "podfile", "fastfile", "gemfile", "podspec": return ruby
        case "sh", "bash", "zsh", "shell", "console", "makefile", "mk", "dockerfile", "env": return shell
        case "json", "jsonc", "resolved": return json
        case "yml", "yaml", "toml", "ini", "cfg", "conf", "xcconfig": return settings
        case "css", "scss", "less": return css
        case "sql": return sql
        case "html", "xml", "plist", "storyboard", "xib", "svg", "entitlements", "xcscheme", "pbxproj": return end == "pbxproj" ? json : markup
        default: return nil
        }
    }

    private static func set(_ text: String) -> Set<String> { Set(text.split(separator: " ").map(String.init)) }

    private static let swift = CodeLanguage(
        words: set("actor any as associatedtype async await borrowing break case catch class consuming continue convenience default defer deinit didSet do dynamic else enum extension fallthrough false fileprivate final for func get guard if import in indirect infix init inout internal is isolated lazy let macro mutating nil nonisolated nonmutating open operator optional override package postfix precedencegroup prefix private protocol public repeat required rethrows return self Self sending set some static struct subscript super switch throw throws true try typealias unowned var weak where while willSet"),
        declares: set("func var let class struct enum protocol actor extension typealias associatedtype case macro"), nests: true, triple: "\"", holes: "\\(", raw: true, directives: true,
        labels: set("as class do else extension for func if import in internal is open operator prefix postfix protocol public private repeat return set some struct subscript switch throw weak where while with"))
    private static let script = CodeLanguage(
        words: set("abstract as async await break case catch class const continue debugger declare default delete do else enum export extends false finally for from function get if implements import in infer instanceof interface keyof let namespace new null of private protected public readonly return satisfies set static super switch this throw true try type typeof undefined var void while with yield any boolean never number object string symbol unknown"),
        declares: set("function class const let var interface type enum namespace"), quotes: "\"'", long: "`", holes: "${")
    private static let python = CodeLanguage(
        words: set("and as assert async await break class continue def del elif else except False finally for from global if import in is lambda match case None nonlocal not or pass raise return True try while with yield self"),
        declares: set("def class"), line: ["#"], block: nil, quotes: "\"'", triple: "\"'")
    private static let c = CodeLanguage(
        words: set("alignas alignof auto bool break case catch char class const constexpr continue default delete do double else enum explicit extern false float for friend goto if inline int long mutable namespace new nil noexcept NO nullptr NULL operator override private protected public register return self short signed sizeof static struct super switch template this throw true try typedef typename union unsigned using virtual void volatile while YES id instancetype nonatomic strong weak copy readonly readwrite"),
        declares: set("class struct enum union namespace"), quotes: "\"'", directives: true)
    private static let java = CodeLanguage(
        words: set("abstract as assert async await boolean break byte by case catch char class companion const constructor continue crossinline data default do double else enum extends false final finally float for foreach fun get if implements import in inline inner instanceof int interface internal is lateinit let long namespace native new null object open operator out override package private protected public readonly record reified required return sealed set short static string super suspend switch synchronized this throw throws transient true try typealias using val var virtual void volatile when where while yield"),
        declares: set("class interface enum object fun val var record"), quotes: "\"'", triple: "\"", directives: true)
    private static let go = CodeLanguage(
        words: set("break case chan const continue default defer else fallthrough for func go goto if import interface map package range return select struct switch type var nil true false iota string int int64 bool error byte rune float64 any"),
        declares: set("func type var const"), quotes: "\"'", long: "`")
    private static let rust = CodeLanguage(
        words: set("as async await break const continue crate dyn else enum extern false fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait true type union unsafe use where while bool char str u8 u16 u32 u64 usize i8 i16 i32 i64 isize f32 f64"),
        declares: set("fn struct enum trait type mod const static"), nests: true, long: "\"")
    private static let ruby = CodeLanguage(
        words: set("alias and begin break case class def defined? do else elsif end ensure false for if in module next nil not or redo rescue retry return self super then true undef unless until when while yield require require_relative"),
        declares: set("def class module"), line: ["#"], block: nil, quotes: "\"'")
    private static let shell = CodeLanguage(
        words: set("if then else elif fi for while until do done case esac in function return exit local export readonly set unset shift break continue echo cd source alias declare trap eval exec FROM RUN COPY ENV WORKDIR CMD ENTRYPOINT ARG"),
        declares: set("function"), line: ["#"], block: nil, quotes: "", long: "\"'", types: false, dollar: true)
    private static let json = CodeLanguage(words: set("true false null"), types: false, keys: true)
    private static let settings = CodeLanguage(words: set("true false null yes no on off"), line: ["#", "//"], block: nil, quotes: "\"'", types: false, dollar: true, keys: true)
    private static let css = CodeLanguage(words: set("important from to and not only"), line: [], quotes: "\"'", types: false, keys: true)
    private static let sql = CodeLanguage(
        words: { let words = set("add all alter and as asc begin between by case column commit constraint create default delete desc distinct drop else end exists foreign from full group having if in index inner insert into is join key left like limit not null on or order outer primary references right rollback select set table then transaction union unique update values view when where with"); return words.union(words.map { $0.uppercased() }) }(),
        line: ["--"], quotes: "'\"", types: false)
    private static let markup = CodeLanguage(line: [], block: ("<!--", "-->"), quotes: "", long: "\"", types: false)
}

/// Goes through the code remembering what a line left open for the next one.
struct CodeReader {
    enum Mode: Equatable {
        case comment(Int)
        case string(quote: UInt16, count: Int, hashes: Int, long: Bool)
        case hole(open: UInt16, close: UInt16, depth: Int)
    }

    let language: CodeLanguage
    var open: [Mode] = []
    private let lines: [[UInt16]], block: (open: [UInt16], close: [UInt16])?, quotes: [UInt16], triple: [UInt16], long: [UInt16], hole: [UInt16]?

    init(_ language: CodeLanguage) {
        self.language = language
        lines = language.line.map { Array($0.utf16) }
        block = language.block.map { (Array($0.open.utf16), Array($0.close.utf16)) }
        quotes = Array(language.quotes.utf16)
        triple = Array(language.triple.utf16)
        long = Array(language.long.utf16)
        hole = language.holes.map { Array($0.utf16) }
    }

    private static let hash: UInt16 = 35, at: UInt16 = 64, dot: UInt16 = 46, slash: UInt16 = 92, dollar: UInt16 = 36, low: UInt16 = 95, paren: UInt16 = 40
    private static func letter(_ unit: UInt16) -> Bool { unit >= 97 && unit <= 122 || unit >= 65 && unit <= 90 || unit == low || unit > 127 }
    private static func digit(_ unit: UInt16) -> Bool { unit >= 48 && unit <= 57 }

    static func spans(_ text: String, _ language: CodeLanguage) -> [CodeSpan] {
        let units = Array(text.utf16)
        var reader = CodeReader(language), found: [CodeSpan] = [], start = 0
        while start <= units.count {
            let end = units[start...].firstIndex(of: 10) ?? units.count
            reader.read(units, start, end, &found)
            start = end + 1
        }
        return found
    }

    mutating func line(_ text: String) -> [CodeSpan] {
        let units = Array(text.utf16)
        var found: [CodeSpan] = []
        read(units, 0, units.count, &found)
        return found
    }

    private mutating func read(_ units: [UInt16], _ start: Int, _ end: Int, _ found: inout [CodeSpan]) {
        var place = start, last = "", dotted = false
        func has(_ text: [UInt16], _ place: Int) -> Bool {
            guard !text.isEmpty, place + text.count <= end else { return false }
            for index in text.indices where units[place + index] != text[index] { return false }
            return true
        }
        func same(_ unit: UInt16, _ place: Int) -> Int { var count = 0; while place + count < end, units[place + count] == unit { count += 1 }; return count }
        func add(_ from: Int, _ to: Int, _ token: CodeToken) { if to > from { found.append(CodeSpan(range: NSRange(location: from, length: to - from), token: token)) } }
        func next(_ from: Int) -> UInt16? { var place = from; while place < end, units[place] == 32 || units[place] == 9 { place += 1 }; return place < end ? units[place] : nil }

        /// After `(` or `,`, and with its colon behind, maybe with the inner name in between.
        func isLabel(_ from: Int, _ to: Int) -> Bool {
            var before = from - 1
            while before >= start, units[before] == 32 || units[before] == 9 { before -= 1 }
            guard before < start || units[before] == Self.paren || units[before] == 44 || units[before] == 91 else { return false }
            if to < end, units[to] == 58 { return true }
            var after = to
            while after < end, units[after] == 32 { after += 1 }
            let name = after
            while after < end, Self.letter(units[after]) || Self.digit(units[after]) { after += 1 }
            return before >= start && after > name && after < end && units[after] == 58
        }

        while place < end {
            switch open.last {
            case .comment(var depth)?:
                let from = place
                while place < end {
                    if has(block!.close, place) { place += block!.close.count; depth -= 1; if depth == 0 { break } }
                    else if language.nests, has(block!.open, place) { place += block!.open.count; depth += 1 }
                    else { place += 1 }
                }
                open[open.count - 1] = .comment(depth)
                if depth == 0 { open.removeLast() }
                add(from, place, .comment)

            case .string(let quote, let count, let hashes, _)?:
                let from = place
                var closed = false, entered = false
                while place < end {
                    if units[place] == Self.slash {
                        // With `#`, only an escape with as many of them counts.
                        guard same(Self.hash, place + 1) >= hashes || hashes == 0 else { place += 1; continue }
                        if hole?.first == Self.slash, place + 1 + hashes < end, units[place + 1 + hashes] == Self.paren { place += 2 + hashes; entered = true; break }
                        place += hashes == 0 ? 2 : 1 + hashes
                        continue
                    }
                    if quote == 96, let hole, hole.first == Self.dollar, has(hole, place) { place += 2; entered = true; break }
                    if units[place] == quote, same(quote, place) >= count, same(Self.hash, place + count) >= hashes { place += count + hashes; closed = true; break }
                    place += 1
                }
                place = min(place, end)
                add(from, place, closed && language.keys && next(place) == 58 ? .type : .string)
                if closed { open.removeLast() }
                if entered { let round = hole?.first == Self.slash; open.append(.hole(open: round ? 40 : 123, close: round ? 41 : 125, depth: 1)) }
                last = ""; dotted = false

            default:
                let unit = units[place]
                if case .hole(let opening, let closing, let depth)? = open.last, unit == opening || unit == closing {
                    let left = depth + (unit == opening ? 1 : -1)
                    if left == 0 { open.removeLast(); add(place, place + 1, .string) } else { open[open.count - 1] = .hole(open: opening, close: closing, depth: left) }
                    place += 1; last = ""; dotted = false
                    continue
                }
                if unit == 32 || unit == 9 { place += 1; continue }
                // In a shell, `a#b` and `$#` are not comments.
                if lines.contains(where: { has($0, place) }), units[place] != Self.hash || place == start || units[place - 1] == 32 || units[place - 1] == 9 || !language.dollar {
                    add(place, end, .comment)
                    place = end
                    continue
                }
                if let block, has(block.open, place) { add(place, place + block.open.count, .comment); place += block.open.count; open.append(.comment(1)); continue }
                let hashes = language.raw ? same(Self.hash, place) : 0
                if place + hashes < end {
                    let quote = units[place + hashes]
                    if quotes.contains(quote) || long.contains(quote) {
                        let three = triple.contains(quote) && same(quote, place + hashes) >= 3
                        add(place, place + hashes + (three ? 3 : 1), .string)
                        place += hashes + (three ? 3 : 1)
                        open.append(.string(quote: quote, count: three ? 3 : 1, hashes: hashes, long: three || long.contains(quote)))
                        continue
                    }
                }
                if unit == Self.at || unit == Self.hash && language.directives || unit == Self.dollar && language.dollar {
                    let from = place
                    place += 1
                    if unit == Self.dollar, place < end, units[place] == 123 { while place < end, units[place] != 125 { place += 1 }; place = min(end, place + 1) }
                    while place < end, Self.letter(units[place]) || Self.digit(units[place]) { place += 1 }
                    if place > from + 1 { add(from, place, .attribute) }
                    last = ""; dotted = false
                    continue
                }
                // `$0` is a name, not a number.
                if unit == Self.dollar, place + 1 < end, Self.digit(units[place + 1]) {
                    place += 1
                    while place < end, Self.digit(units[place]) { place += 1 }
                    continue
                }
                if Self.digit(unit) {
                    let from = place
                    while place < end, Self.letter(units[place]) || Self.digit(units[place]) || units[place] == Self.dot && place + 1 < end && Self.digit(units[place + 1]) { place += 1 }
                    add(from, place, .number)
                    last = ""; dotted = false
                    continue
                }
                if Self.letter(unit) {
                    let from = place
                    while place < end, Self.letter(units[place]) || Self.digit(units[place]) { place += 1 }
                    let word = String(decoding: units[from..<place], as: UTF16.self), after = place < end ? units[place] : 0
                    let capital = unit >= 65 && unit <= 90
                    if language.labels.contains(word), isLabel(from, place) {}
                    else if language.words.contains(word), !dotted || word == "self" || word == "init" || word == "Self" { add(from, place, .keyword) }
                    else if language.keys, next(place) == 58 || next(place) == 61 { add(from, place, .type) }
                    else if language.declares.contains(last), !dotted { add(from, place, .declaration) }
                    else if language.types, capital { add(from, place, .type) }
                    else if after == Self.paren || dotted && language.types { add(from, place, .call) }
                    last = word; dotted = false
                    continue
                }
                dotted = unit == Self.dot
                if !dotted { last = "" }
                place += 1
            }
        }
        // What cannot go on in the next line ends here.
        while let index = open.firstIndex(where: { if case .string(_, _, _, let long) = $0 { return !long }; return false }) { open.removeSubrange(index...) }
    }
}

/// One row of a change, or of a whole function.
struct CodeRow: Equatable {
    enum Kind { case same, added, removed, gap }
    let number: Int?
    let kind: Kind
    let text: String

    init(number: Int?, kind: Kind, text: String) { self.number = number; self.kind = kind; self.text = text }

    init(_ line: FileChange.Line) {
        self.init(number: line.new ?? line.old, kind: line.kind == .added ? .added : line.kind == .removed ? .removed : line.kind == .section ? .gap : .same, text: line.text)
    }

    /// What was and what is are read apart: a text that opens in a removed line does not reach the ones that stay.
    static func spans(_ rows: [CodeRow], _ language: CodeLanguage?) -> [[CodeSpan]] {
        guard let language else { return rows.map { _ in [] } }
        var old = CodeReader(language), new = old
        var found: [[CodeSpan]] = []
        found.reserveCapacity(rows.count)
        for (index, row) in rows.enumerated() {
            if index == 0 || row.kind == .gap {
                // The piece can begin inside a comment: it closes before any other opens.
                let piece = rows[(row.kind == .gap ? index + 1 : index)...].prefix { $0.kind != .gap }
                let inside = language.block.map { block in
                    piece.lazy.compactMap { row -> Bool? in
                        guard let close = row.text.range(of: block.close) else { return row.text.contains(block.open) ? false : nil }
                        return row.text.range(of: block.open).map { $0.lowerBound > close.lowerBound } ?? true
                    }.first == true
                } ?? false
                old.open = inside ? [.comment(1)] : []
                new.open = old.open
            }
            switch row.kind {
            case .gap: found.append([])
            case .added: found.append(new.line(row.text))
            case .removed: found.append(old.line(row.text))
            case .same:
                let together = old.open == new.open
                found.append(new.line(row.text))
                if together { old.open = new.open } else { _ = old.line(row.text) }
            }
        }
        return found
    }
}

import Foundation

/// What a test file checks, read as text: comments do not count, and neither does what is inside a string.
/// It does not understand the code. It only compares one version with another.
struct TestReading: Sendable {
    struct Assertion: Hashable, Sendable {
        /// Without spaces nor the ways of writing the same thing.
        let key: String
        /// As a person reads it.
        let text: String
    }

    private(set) var assertions: [Assertion] = []
    private(set) var tests = 0
    private(set) var skips = 0

    private enum Mark: UInt8, Sendable { case code, string, comment }
    private let bytes: [UInt8]
    private var marks: [Mark]
    private let kind: String

    init(_ text: String, path: String) {
        bytes = Array(text.utf8)
        marks = [Mark](repeating: .code, count: bytes.count)
        kind = (path as NSString).pathExtension.lowercased()
        classify()
        read()
        countSkips()
    }

    // MARK: Comments and strings

    private var hash: Bool { ["py", "rb", "sh", "yml", "yaml", "toml", "ex", "exs", "r"].contains(kind) }
    private var singleQuotes: Bool { hash || ["js", "jsx", "ts", "tsx", "mjs", "cjs", "mts", "cts", "php", "dart", "groovy", "vue", "svelte"].contains(kind) }
    private var nested: Bool { ["swift", "rs", "kt", "kts", "scala"].contains(kind) }

    private func at(_ index: Int, _ text: StaticString) -> Bool {
        let count = text.utf8CodeUnitCount
        guard index + count <= bytes.count else { return false }
        return text.withUTF8Buffer { buffer in (0..<count).allSatisfy { bytes[index + $0] == buffer[$0] } }
    }

    private mutating func paint(_ from: Int, _ to: Int, _ mark: Mark) { for index in from..<min(to, bytes.count) { marks[index] = mark } }

    private mutating func classify() {
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if hash ? byte == UInt8(ascii: "#") : at(index, "//") {
                var end = index
                while end < bytes.count, bytes[end] != 10 { end += 1 }
                paint(index, end, .comment); index = end
            } else if !hash, at(index, "/*") {
                var end = index + 2, depth = 1
                while end < bytes.count, depth > 0 {
                    if at(end, "*/") { depth -= 1; end += 2 } else if nested, at(end, "/*") { depth += 1; end += 2 } else { end += 1 }
                }
                paint(index, end, .comment); index = end
            } else if let end = string(from: index) {
                paint(index, end, .string); index = end
            } else { index += 1 }
        }
    }

    /// Where the string that begins here ends, or nil if none does.
    private func string(from start: Int) -> Int? {
        var index = start, pounds = 0
        if kind == "swift" { while index < bytes.count, bytes[index] == UInt8(ascii: "#") { index += 1; pounds += 1 } }
        guard index < bytes.count else { return nil }
        let quote = bytes[index]
        let double = quote == UInt8(ascii: "\""), single = quote == UInt8(ascii: "'"), back = quote == UInt8(ascii: "`")
        guard double || single || back else { return nil }
        if single, !singleQuotes {
            // A character, or something else such as a lifetime.
            for end in (index + 2)..<max(index + 3, min(index + 5, bytes.count)) where end < bytes.count && bytes[end] == quote { return end + 1 }
            return nil
        }
        if back, !["js", "jsx", "ts", "tsx", "mjs", "cjs", "mts", "cts", "go", "vue", "svelte"].contains(kind) { return nil }
        let triple = !back && index + 2 < bytes.count && bytes[index + 1] == quote && bytes[index + 2] == quote
        index += triple ? 3 : 1
        while index < bytes.count {
            let byte = bytes[index]
            if byte == UInt8(ascii: "\\"), !(back && kind == "go"), pounds == 0 {
                if kind == "swift", index + 1 < bytes.count, bytes[index + 1] == UInt8(ascii: "(") {
                    // The value inside can have its own strings.
                    var depth = 1
                    index += 2
                    while index < bytes.count, depth > 0 {
                        if let end = string(from: index) { index = end; continue }
                        if bytes[index] == UInt8(ascii: "(") { depth += 1 } else if bytes[index] == UInt8(ascii: ")") { depth -= 1 }
                        index += 1
                    }
                } else { index += 2 }
                continue
            }
            if byte == quote {
                let size = triple ? 3 : 1
                if (0..<size).allSatisfy({ index + $0 < bytes.count && bytes[index + $0] == quote }),
                   (0..<pounds).allSatisfy({ index + size + $0 < bytes.count && bytes[index + size + $0] == UInt8(ascii: "#") }) { return index + size + pounds }
            }
            if byte == 10, !triple, !back { return index }
            index += 1
        }
        return bytes.count
    }

    // MARK: Assertions

    private static func isWord(_ byte: UInt8) -> Bool {
        byte >= 48 && byte <= 57 || byte >= 65 && byte <= 90 || byte >= 97 && byte <= 122 || byte == 95 || byte >= 128
    }
    private static func isSpace(_ byte: UInt8) -> Bool { byte == 32 || byte == 9 || byte == 10 || byte == 13 }

    /// The next byte of code from here, without spaces nor comments.
    private func next(_ index: Int) -> Int? {
        var index = index
        while index < bytes.count { if marks[index] != .comment, !Self.isSpace(bytes[index]) { return index }; index += 1 }
        return nil
    }

    private func previousWord(_ index: Int) -> String {
        var end = index
        while end > 0, Self.isSpace(bytes[end - 1]) { end -= 1 }
        var start = end
        while start > 0, Self.isWord(bytes[start - 1]) || bytes[start - 1] == UInt8(ascii: "@") { start -= 1 }
        return String(decoding: bytes[start..<end], as: UTF8.self)
    }

    private mutating func read() {
        var index = 0, attributes = 0, functions = 0
        while index < bytes.count {
            guard marks[index] == .code, Self.isWord(bytes[index]) || bytes[index] == UInt8(ascii: "@") else { index += 1; continue }
            var end = index + 1
            while end < bytes.count, marks[end] == .code, Self.isWord(bytes[end]) { end += 1 }
            let word = String(decoding: bytes[index..<end], as: UTF8.self)
            let before = index > 0 && marks[index - 1] == .code ? bytes[index - 1] : 0
            let after = next(end).map { bytes[$0] } ?? 0
            if let start = assertion(word, at: index, before: before, after: after) {
                let stop = statement(from: start, at: end)
                add(start, stop)
                index = max(stop, end)
                continue
            }
            switch word {
            case "@Test", "@ParameterizedTest": attributes += 1
            case "test" where kind == "rs" && before == UInt8(ascii: "["): attributes += 1
            case "it", "test", "specify":
                if singleQuotes, before != UInt8(ascii: "."), [UInt8(ascii: "("), UInt8(ascii: "."), UInt8(ascii: "'"), UInt8(ascii: "\"")].contains(after) { functions += 1 }
            default:
                if word.lowercased().hasPrefix("test"), ["func", "def", "fun"].contains(previousWord(index)) { functions += 1 }
            }
            index = end
        }
        tests = max(attributes, functions)
    }

    private func assertion(_ word: String, at index: Int, before: UInt8, after: UInt8) -> Int? {
        let open = after == UInt8(ascii: "("), dot = after == UInt8(ascii: "."), lower = word.lowercased()
        let pound = before == UInt8(ascii: "#"), member = before == UInt8(ascii: ".")
        if ["func", "def", "function", "fun", "fn", "class", "import"].contains(previousWord(index)) { return nil }
        if word == "expect" { return open || dot ? index : nil }
        if word == "require" { return pound && open || kind == "go" && dot ? index : nil }
        if ["XCTFail", "XCTUnwrap"].contains(word) || word.hasPrefix("XCTAssert") { return open ? index : nil }
        if lower.hasPrefix("assert") { return open || dot || after == UInt8(ascii: "!") || word == "assert" && kind == "py" ? index : nil }
        if word == "raises" { return member && open ? index : nil }
        if kind == "go", member, open, word.hasPrefix("Error") || word.hasPrefix("Fatal"), previousWord(index - 1) == "t" { return index }
        if word == "should", member {
            var start = index
            while start > 0, bytes[start - 1] != 10 { start -= 1 }
            return next(start)
        }
        return nil
    }

    /// Until its line ends, unless it goes on in the next one.
    private func statement(from start: Int, at begin: Int) -> Int {
        var index = begin, depth = 0, last: UInt8 = 0
        while index < bytes.count {
            if marks[index] != .code { if marks[index] == .string { last = UInt8(ascii: "\"") }; index += 1; continue }
            let byte = bytes[index]
            switch byte {
            case UInt8(ascii: "("), UInt8(ascii: "["), UInt8(ascii: "{"): depth += 1
            case UInt8(ascii: ")"), UInt8(ascii: "]"), UInt8(ascii: "}"):
                if depth == 0 { return index }
                depth -= 1
            case UInt8(ascii: ";") where depth == 0: return index
            case UInt8(ascii: ",") where depth == 0 && kind != "py": return index
            case 10 where depth == 0:
                let goesOn = [UInt8(ascii: "\\"), UInt8(ascii: "="), UInt8(ascii: "+"), UInt8(ascii: "-"), UInt8(ascii: "&"), UInt8(ascii: "|"), UInt8(ascii: ",")].contains(last)
                if !goesOn, next(index).map({ bytes[$0] == UInt8(ascii: ".") }) != true { return index }
            default: break
            }
            if !Self.isSpace(byte) { last = byte }
            index += 1
        }
        return bytes.count
    }

    /// The spaces before the quotes that close a long text.
    private func margin(of index: Int) -> Int {
        var end = index
        while end < bytes.count, marks[end] == .string { end += 1 }
        while end > index, bytes[end - 1] == UInt8(ascii: "#") || bytes[end - 1] == UInt8(ascii: "\"") { end -= 1 }
        var count = 0
        while end - count > 0, bytes[end - count - 1] == 32 || bytes[end - count - 1] == 9 { count += 1 }
        return count
    }

    private static func isNumber(_ key: [UInt8]) -> Bool {
        let word = key.reversed().prefix { isWord($0) }
        return word.last.map { $0 >= 48 && $0 <= 57 } ?? false
    }

    private mutating func add(_ start: Int, _ end: Int) {
        var key: [UInt8] = [], text: [UInt8] = []
        var margin = 0
        for index in start..<end where marks[index] != .comment {
            let byte = bytes[index]
            if marks[index] == .string {
                // Both quotes write the same text.
                let edge = byte == UInt8(ascii: "'") && (index == 0 || marks[index - 1] != .string || index + 1 == bytes.count || marks[index + 1] != .string)
                // In Swift, the margin of a long text is not part of it.
                if kind == "swift", byte == 32 || byte == 9, margin > 0 { margin -= 1; continue }
                margin = 0
                if kind == "swift", byte == 10 { margin = self.margin(of: index) }
                key.append(edge ? UInt8(ascii: "\"") : byte)
                text.append(byte == 10 ? 32 : byte)
                continue
            }
            if Self.isSpace(byte) {
                if text.last != 32 { text.append(32) }
                continue
            }
            if byte == UInt8(ascii: "\\") { continue }
            // 1_000 is 1000.
            if byte == UInt8(ascii: "_"), let last = key.last, last >= 48, last <= 57, index + 1 < end, bytes[index + 1] >= 48, bytes[index + 1] <= 57, Self.isNumber(key) { text.append(byte); continue }
            if [UInt8(ascii: ")"), UInt8(ascii: "]"), UInt8(ascii: "}")].contains(byte), key.last == UInt8(ascii: ",") { key.removeLast() }
            // `is not` and `isnot` cannot be the same.
            if Self.isWord(byte), let last = key.last, Self.isWord(last), index > start, marks[index - 1] != .code || !Self.isWord(bytes[index - 1]) { key.append(32) }
            key.append(byte); text.append(byte)
        }
        assertions.append(Assertion(key: String(decoding: key, as: UTF8.self), text: String(decoding: text, as: UTF8.self).trimmingCharacters(in: .whitespaces)))
    }

    // MARK: Skipped tests

    private static let skipping = ["it.skip(", "test.skip(", "describe.skip(", "test.todo(", "it.todo(", "xit(", "xtest(", "xdescribe(", "fit(", "fdescribe(",
                                   "it.only(", "test.only(", "describe.only(", "it.fails(", "test.fails(", "XCTSkip", ".disabled(", "withKnownIssue", "@Disabled", "@Ignore",
                                   "pytest.mark.skip", "pytest.mark.xfail", "unittest.skip", "t.Skip", "#[ignore"].map { Array($0.utf8) }

    private mutating func countSkips() {
        let code = bytes.indices.filter { marks[$0] == .code }.map { bytes[$0] }
        for word in Self.skipping {
            var index = 0
            while index + word.count <= code.count {
                if code[index] == word[0], index == 0 || !Self.isWord(word[0]) || !Self.isWord(code[index - 1]), code[index..<(index + word.count)].elementsEqual(word) { skips += 1 }
                index += 1
            }
        }
    }
}

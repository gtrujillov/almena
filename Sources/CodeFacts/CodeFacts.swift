import Foundation

/// What the indexer tells about one file. It travels as one line of JSON.
public struct FileFacts: Codable, Equatable, Sendable {
    public struct Symbol: Codable, Equatable, Sendable {
        public enum Kind: String, Codable, Sendable { case type, function }
        public var name: String
        public var kind: Kind
        /// The type or function that contains it.
        public var container: String
        /// First and last line, starting at 1.
        public var line: Int
        public var end: Int
        /// The declaration without its body.
        public var signature: String

        public init(name: String, kind: Kind, container: String, line: Int, end: Int, signature: String) {
            self.name = name
            self.kind = kind
            self.container = container
            self.line = line
            self.end = end
            self.signature = signature
        }
    }

    public var path: String
    public var symbols: [Symbol]
    /// Part of the file could not be understood.
    public var partial: Bool

    public init(path: String, symbols: [Symbol] = [], partial: Bool = false) {
        self.path = path
        self.symbols = symbols
        self.partial = partial
    }
}

public struct IndexOrder: Codable, Sendable {
    public var root: String
    public var files: [String]
    /// One after another, to find out which one is the problem.
    public var inOrder: Bool

    public init(root: String, files: [String], inOrder: Bool = false) {
        self.root = root
        self.files = files
        self.inOrder = inOrder
    }
}

public enum CodeLanguage: String, CaseIterable, Sendable {
    case swift, typescript, tsx, python

    public init?(path: String) {
        switch (path as NSString).pathExtension.lowercased() {
        case "swift": self = .swift
        case "ts", "mts", "cts": self = .typescript
        case "tsx", "js", "jsx", "mjs", "cjs": self = .tsx
        case "py", "pyi": self = .python
        default: return nil
        }
    }
}

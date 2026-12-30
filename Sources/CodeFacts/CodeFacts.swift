import Foundation

/// What the reader tells about one file. It travels as one line of JSON.
///
/// An expression such as `cart.items.total(tax: 1)` is a chain: `["cart", "items", "total(tax:)"]`.
/// `?` is something that the text alone does not tell, and `:Cart` is a type.
public struct FileFacts: Codable, Equatable, Sendable {
    public struct Symbol: Codable, Equatable, Sendable {
        /// `value` is a property that runs code, such as the body of a view.
        public enum Kind: String, Codable, Sendable { case type, function, value }
        /// With the labels of its parameters: `pay(_:to:)`.
        public var name: String
        public var kind: Kind
        /// The type that contains it.
        public var container: String
        /// First and last line, starting at 1.
        public var line: Int
        public var end: Int
        /// Changes with the code, but not with its spaces or comments.
        public var print = ""
        public var returns: String?
        /// Only of a type: what it is made from, and its stored properties.
        public var inherits: [String] = []
        public var fields: [String: [String]] = [:]
        /// Only of what runs: its variables, and everything that it uses.
        public var locals: [String: [String]] = [:]
        public var uses: [[String]] = []
        public var test = false
        /// It has no code of its own: it is in a protocol.
        public var promise = false

        public init(name: String, kind: Kind, container: String, line: Int, end: Int) {
            self.name = name
            self.kind = kind
            self.container = container
            self.line = line
            self.end = end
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
    /// The files that are not read from the disk, such as the ones from before.
    public var texts: [String: String]
    /// One after another, to find out which one is the problem.
    public var inOrder: Bool

    public init(root: String, files: [String], texts: [String: String] = [:], inOrder: Bool = false) {
        self.root = root
        self.files = files
        self.texts = texts
        self.inOrder = inOrder
    }

    public static func reads(_ path: String) -> Bool { (path as NSString).pathExtension.lowercased() == "swift" }
}

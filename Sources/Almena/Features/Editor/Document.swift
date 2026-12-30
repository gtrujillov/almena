//
//  Document.swift
//  Almena
//
//  Created by Gonzalo Trujillo Vallejo on 29/12/2026.
//

import Foundation
import Observation

@MainActor @Observable
final class Document: Identifiable {
    let id = UUID()
    let url: URL
    /// Where to start reading.
    let line: Int?
    private var original: Data
    private static let maxBytes = 2_000_000
    var text: String
    var dirty: Bool { Data(text.utf8) != original }

    init(url: URL, line: Int? = nil) throws {
        self.url = url
        self.line = line
        let value = try LocalTextFile.read(url, limit: Self.maxBytes)
        original = Data(value.utf8)
        text = value
    }

    /// The line where to start, without its line break.
    var start: NSRange? {
        guard let line, line > 0 else { return nil }
        let text = text as NSString
        var range = NSRange(location: 0, length: 0), end = 0
        for _ in 0..<line {
            guard end < text.length else { return nil }
            var next = 0, contents = 0
            text.getLineStart(nil, end: &next, contentsEnd: &contents, for: NSRange(location: end, length: 0))
            range = NSRange(location: end, length: contents - end)
            end = next
        }
        return range
    }

    func save() throws {
        let next = Data(text.utf8)
        guard next.count <= Self.maxBytes else { throw LocalTextFile.Issue.tooLarge(Self.maxBytes) }
        guard !next.contains(0) else { throw LocalTextFile.Issue.encoding }
        guard try Data(LocalTextFile.read(url, limit: Self.maxBytes).utf8) == original else { throw Issue.changed }
        try next.write(to: url, options: .atomic)
        original = next
    }
    enum Issue: LocalizedError {
        case changed
        var errorDescription: String? {
            L("Another process changed this file. Copy your changes before opening it again.")
        }
    }
}

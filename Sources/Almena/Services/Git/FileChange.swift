import Foundation

struct FileChange: Identifiable, Equatable {
    enum Kind { case added, deleted, renamed, modified }
    struct Line: Identifiable, Equatable {
        enum Kind { case context, added, removed, section }
        let id: Int
        let kind: Kind
        let old: Int?
        let new: Int?
        let text: String
    }

    var path: String
    /// Its name before, if it changed.
    var previous: String?
    var kind = Kind.modified
    var binary = false
    var lines: [Line] = []
    var id: String { path }
    var added: Int { lines.lazy.filter { $0.kind == .added }.count }
    var removed: Int { lines.lazy.filter { $0.kind == .removed }.count }

    static func untracked(_ path: String, in root: URL) -> FileChange {
        var change = FileChange(path: path, kind: .added)
        guard let text = try? LocalTextFile.read(root.appendingPathComponent(path), limit: 512 * 1024) else {
            change.binary = true
            return change
        }
        var rows = text.components(separatedBy: "\n")
        if rows.last == "" { rows.removeLast() }
        change.lines = rows.enumerated().map { Line(id: $0, kind: .added, old: nil, new: $0 + 1, text: $1) }
        return change
    }

    static func parse(_ diff: String) -> [FileChange] {
        var files: [FileChange] = []
        var old = 0, new = 0, oldLeft = 0, newLeft = 0

        func name(_ text: Substring) -> String? {
            var value = String(text)
            if value.hasSuffix("\t") { value.removeLast() }
            guard value != "/dev/null" else { return nil }
            if value.hasPrefix("\""), value.hasSuffix("\"") { value = String(value.dropFirst().dropLast()) }
            return value.hasPrefix("a/") || value.hasPrefix("b/") ? String(value.dropFirst(2)) : value
        }

        for row in diff.split(separator: "\n", omittingEmptySubsequences: false) {
            if row.hasPrefix("diff --git "), oldLeft <= 0, newLeft <= 0 {
                let header = row.dropFirst("diff --git ".count)
                let path = header.range(of: " b/", options: .backwards).map { String(header[$0.upperBound...]) } ?? String(header)
                files.append(FileChange(path: path))
                continue
            }
            guard !files.isEmpty else { continue }
            let last = files.count - 1
            func add(_ kind: Line.Kind, _ oldLine: Int?, _ newLine: Int?, _ text: Substring) {
                files[last].lines.append(Line(id: files[last].lines.count, kind: kind, old: oldLine, new: newLine, text: String(text)))
            }
            if oldLeft > 0 || newLeft > 0 {
                switch row.first {
                case "+": add(.added, nil, new, row.dropFirst()); new += 1; newLeft -= 1
                case "-": add(.removed, old, nil, row.dropFirst()); old += 1; oldLeft -= 1
                case "\\": break
                default: add(.context, old, new, row.dropFirst()); old += 1; new += 1; oldLeft -= 1; newLeft -= 1
                }
            } else if row.hasPrefix("@@ ") {
                let parts = row.split(separator: " ")
                func range(_ text: Substring) -> (Int, Int) {
                    let numbers = text.dropFirst().split(separator: ",").compactMap { Int($0) }
                    return (numbers.first ?? 0, numbers.count > 1 ? numbers[1] : 1)
                }
                guard parts.count >= 3 else { continue }
                (old, oldLeft) = range(parts[1])
                (new, newLeft) = range(parts[2])
                add(.section, nil, nil, row)
            } else if row.hasPrefix("+++ ") { if let path = name(row.dropFirst(4)) { files[last].path = path } }
            else if row.hasPrefix("--- ") { if let path = name(row.dropFirst(4)) { files[last].path = path } }
            else if row.hasPrefix("new file") { files[last].kind = .added }
            else if row.hasPrefix("deleted file") { files[last].kind = .deleted }
            else if row.hasPrefix("rename from ") { files[last].previous = String(row.dropFirst(12)) }
            else if row.hasPrefix("rename to ") { files[last].kind = .renamed; files[last].path = String(row.dropFirst(10)) }
            else if row.hasPrefix("Binary files") { files[last].binary = true }
        }
        return files
    }
}

struct ReviewComment: Identifiable, Equatable {
    let id = UUID()
    let path: String
    let line: Int?
    let code: String
    let text: String

    static func message(_ comments: [ReviewComment]) -> String {
        let items = comments.map { comment in
            let place = comment.path + (comment.line.map { ":\($0)" } ?? "")
            let code = comment.code.trimmingCharacters(in: .whitespaces)
            return "- \(place)" + (code.isEmpty ? "" : " `\(code.prefix(160))`") + "\n  \(comment.text)"
        }
        return ([L("Please address these review comments:"), ""] + items).joined(separator: "\n")
    }
}

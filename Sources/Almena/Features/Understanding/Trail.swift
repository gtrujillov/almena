import Foundation
import Observation

/// Something the agent did with a file, or a search. Only what it has reported as done.
struct Visit: Codable, Equatable {
    enum Kind: String, Codable { case search, look, named, change }
    var kind: Kind
    /// The file, or what it searched for.
    var place: String
    /// The last thing the agent said before changing it.
    var said: String?
    var date = Date.now
}

/// The way to the solution: where the agent began, what it followed and where it ended. It never asks the model for it.
@MainActor @Observable
final class Trail {
    static let limit = 1_500
    private(set) var visits: [Visit]
    private let folder: URL

    init(folder: URL, visits: [Visit] = []) {
        // Without its final slash, relative paths would begin in the folder above.
        self.folder = URL(fileURLWithPath: folder.standardizedFileURL.path, isDirectory: true)
        self.visits = visits
    }

    /// `said` is the last text of the agent. Helpers do not report theirs.
    func receive(_ data: Data, said: String? = nil) {
        guard let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any], body["hook_event_name"] as? String == "PostToolUse",
              let tool = body["tool_name"] as? String, let input = body["tool_input"] as? [String: Any] else { return }
        let base = (body["cwd"] as? String).map { URL(fileURLWithPath: $0, isDirectory: true) } ?? folder
        func file(_ keys: String...) -> String? {
            keys.lazy.compactMap { input[$0] as? String }.first { !$0.isEmpty }.map { URL(fileURLWithPath: $0, relativeTo: base).standardizedFileURL.path }
        }
        switch Step(id: "", tool: tool, detail: "").kind {
        case .read: if let path = file("file_path", "notebook_path") { add(Visit(kind: .look, place: path)) }
        case .edit:
            let words = body["agent_id"] == nil ? said.flatMap(Self.last) : nil
            if let path = file("file_path", "notebook_path") { add(Visit(kind: .change, place: path, said: words)) }
        case .search: if let text = (input["pattern"] ?? input["query"]) as? String, tool != "ToolSearch", !text.isEmpty { add(Visit(kind: .search, place: String(text.prefix(200)))) }
        case .run: for path in Self.files(in: input["command"] as? String ?? "", from: base) { add(Visit(kind: .named, place: path)) }
        case .web, .agent, .other: break
        }
    }

    private func add(_ visit: Visit) {
        // Reading a file in several parts is one visit.
        if let last = visits.last, last.kind == visit.kind, last.place == visit.place, last.said == visit.said { return }
        visits.append(visit)
        if visits.count > Self.limit { visits.removeFirst(visits.count - Self.limit) }
    }

    /// The last paragraph is the closest to what the agent did next.
    private static func last(_ text: String) -> String? {
        let part = text.components(separatedBy: "\n\n").last { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard let part = part?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        return part.count > 300 ? part.prefix(299) + "…" : part
    }

    /// The files that a command names. It does not say what the command did with them.
    static func files(in command: String, from base: URL) -> [String] {
        var found: [String] = []
        for word in command.prefix(4_000).split(whereSeparator: { $0.isWhitespace || "\"'`;|&()<>=,".contains($0) }).prefix(60) {
            guard word.contains(where: { $0 == "." || $0 == "/" }), !word.hasPrefix("-") else { continue }
            let path = URL(fileURLWithPath: String(word), relativeTo: base).standardizedFileURL.path
            var folder: ObjCBool = false
            if !found.contains(path), FileManager.default.fileExists(atPath: path, isDirectory: &folder), !folder.boolValue { found.append(path) }
        }
        return found
    }
}

/// The trail as a person reads it: each file once, where the agent met it for the first time.
struct Route: Equatable {
    struct Stop: Equatable, Identifiable {
        var kind: Visit.Kind
        /// A path of the project, or the text of a search.
        var name: String
        var said: String?
        var id: String { (kind == .search ? "?" : "/") + name }
    }
    var stops: [Stop] = []

    /// `place` gives the path inside the project, or nil if it is not in it. `changed` are the files that really are different.
    init(_ visits: [Visit], changed: Set<String> = [], place: (String) -> String?) {
        var known: [String: Int] = [:], words: String?
        for visit in visits {
            guard let name = visit.kind == .search ? visit.place : place(visit.place) else { continue }
            var stop = Stop(kind: visit.kind, name: name)
            if visit.kind != .search, changed.contains(name) { stop.kind = .change }
            // The same words are not repeated for each file that they explain.
            if visit.kind == .change, visit.said != words { stop.said = visit.said; words = visit.said }
            guard let index = known[stop.id] else {
                known[stop.id] = stops.count
                stops.append(stop)
                continue
            }
            if stop.kind == .change || stops[index].kind == .named { stops[index].kind = stop.kind }
            if stops[index].said == nil { stops[index].said = stop.said }
        }
    }

    func count(_ kinds: Visit.Kind...) -> Int { stops.lazy.filter { kinds.contains($0.kind) }.count }
}

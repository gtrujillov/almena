import Foundation
import Observation

/// What the agent did in one tool call.
struct Step: Identifiable, Equatable {
    enum Kind { case read, edit, run, search, web, agent, other }
    enum State { case running, done, failed, stopped }
    struct Line: Equatable {
        enum Kind { case same, added, removed }
        let number: Int
        let kind: Kind
        let text: String
    }
    let id: String
    let tool: String
    let detail: String
    var state = State.running
    var output = ""
    /// What an edit changed.
    var changes: [Line] = []

    var kind: Kind {
        switch tool {
        case "Read", "NotebookRead": return .read
        case "Edit", "Write", "MultiEdit", "NotebookEdit": return .edit
        case "Bash", "BashOutput", "KillShell": return .run
        case "Grep", "Glob", "LS", "ToolSearch": return .search
        case "WebFetch", "WebSearch": return .web
        case "Task", "Agent": return .agent
        default: return .other
        }
    }
}

/// One message from the user and everything that followed.
struct Turn: Identifiable, Equatable {
    enum Part: Identifiable, Equatable {
        case text(id: String, pieces: [Int: String])
        case steps([Step])
        var id: String {
            switch self {
            case .text(let id, _): return id
            case .steps(let steps): return steps.first?.id ?? ""
            }
        }
        var text: String {
            guard case .text(_, let pieces) = self else { return "" }
            return pieces.sorted { $0.key < $1.key }.map(\.value).joined()
        }
    }
    let id = UUID()
    /// Identifies the message for the agent, so that late reports find their place.
    var key = ""
    let prompt: String
    var date = Date.now
    var parts: [Part] = []

    /// What the agent said, as it wrote it.
    var answer: String { parts.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n\n") }
    var steps: [Step] { parts.flatMap { part in if case .steps(let steps) = part { return steps } else { return [] } } }
    var edited: [String] {
        var seen = Set<String>()
        return steps.filter { $0.kind == .edit && $0.state == .done }.map(\.detail).filter { seen.insert($0).inserted }
    }
}

/// The conversation as the agent itself reports it while it works. Almena never asks the model for it.
@MainActor @Observable
final class Talk {
    private(set) var turns: [Turn] = []
    /// The agent continues a conversation whose beginning only the terminal has.
    private(set) var continued = false
    private let folder: URL
    private static let kept = 12_000

    init(folder: URL) { self.folder = folder }

    func receive(_ data: Data) {
        guard let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              // Helpers launched by the agent have their own conversation.
              body["agent_id"] == nil, let name = body["hook_event_name"] as? String else { return }
        func text(_ key: String) -> String { body[key] as? String ?? "" }
        switch name {
        case "SessionStart":
            if text("source") == "clear" { turns = []; continued = false }
            if text("source") == "resume" { continued = true }
        case "UserPromptSubmit":
            settle()
            turns.append(Turn(key: text("prompt_id"), prompt: text("prompt")))
            if turns.count > 200 { turns.removeFirst(turns.count - 200) }
        case "MessageDisplay":
            guard let index = body["index"] as? Int else { return }
            write(text("delta"), at: index, of: text("message_id"), in: text("prompt_id"))
        case "PreToolUse": begin(text("tool_use_id"), text("tool_name"), body["tool_input"] as? [String: Any] ?? [:])
        case "PostToolUse": finish(text("tool_use_id"), .done, Self.output(body["tool_response"]), Self.changes(body["tool_response"]))
        case "PostToolUseFailure": finish(text("tool_use_id"), .failed, text("error"))
        case "Stop":
            // Some configurations do not report the text while it is written.
            let last = text("last_assistant_message")
            if let turn = turns.last, !last.isEmpty, !turn.parts.contains(where: { !$0.text.isEmpty }) { write(last, at: 0, of: Self.summary, in: turn.key) }
        default: break
        }
    }

    struct Place: Equatable {
        let turn: UUID
        /// Nil if it is in the message of the user.
        var part: String?
    }

    func find(_ query: String) -> [Place] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        func has(_ text: String) -> Bool { text.localizedStandardContains(query) }
        return turns.flatMap { turn in
            (has(turn.prompt) ? [Place(turn: turn.id)] : []) + turn.parts.filter { part in
                guard case .steps(let steps) = part else { return has(part.text) }
                return steps.contains { has($0.detail) || has($0.output) || $0.changes.contains { has($0.text) } }
            }.map { Place(turn: turn.id, part: $0.id) }
        }
    }

    private func edit(_ change: (inout Turn) -> Void) {
        if turns.isEmpty { turns.append(Turn(prompt: "")) }
        change(&turns[turns.count - 1])
    }

    /// Without a result by the end of the turn, a tool was denied or interrupted.
    func settle() {
        guard let turn = turns.indices.last else { return }
        for part in turns[turn].parts.indices {
            guard case .steps(var steps) = turns[turn].parts[part], steps.contains(where: { $0.state == .running }) else { continue }
            for index in steps.indices where steps[index].state == .running { steps[index].state = .stopped }
            turns[turn].parts[part] = .steps(steps)
        }
    }

    /// The final message, as told at the end of the turn. The report of the message itself replaces it.
    private static let summary = "summary"

    private func write(_ delta: String, at index: Int, of message: String, in key: String) {
        // Reports may arrive out of order, even after the turn has ended.
        for turn in turns.indices.reversed().prefix(3) {
            for part in turns[turn].parts.indices {
                guard case .text(message, var pieces) = turns[turn].parts[part] else { continue }
                pieces[index] = delta
                turns[turn].parts[part] = .text(id: message, pieces: pieces)
                return
            }
        }
        if turns.isEmpty { turns.append(Turn(key: key, prompt: "")) }
        let turn = turns.lastIndex { $0.key == key } ?? turns.count - 1
        let part = Turn.Part.text(id: message, pieces: [index: delta])
        if let place = turns[turn].parts.firstIndex(where: { $0.id == Self.summary }) { turns[turn].parts[place] = part }
        else { turns[turn].parts.append(part) }
    }

    private func begin(_ id: String, _ tool: String, _ input: [String: Any]) {
        let step = Step(id: id, tool: tool, detail: detail(input))
        edit { turn in
            if case .steps(let steps) = turn.parts.last { turn.parts[turn.parts.count - 1] = .steps(steps + [step]) }
            else { turn.parts.append(.steps([step])) }
        }
    }

    private func finish(_ id: String, _ state: Step.State, _ output: String, _ changes: [Step.Line] = []) {
        for turn in turns.indices.reversed() {
            for part in turns[turn].parts.indices {
                guard case .steps(var steps) = turns[turn].parts[part], let index = steps.firstIndex(where: { $0.id == id }) else { continue }
                steps[index].state = state
                steps[index].output = String(output.suffix(Self.kept))
                steps[index].changes = changes
                turns[turn].parts[part] = .steps(steps)
                return
            }
        }
    }

    private func detail(_ input: [String: Any]) -> String {
        for key in ["file_path", "notebook_path", "path", "command", "pattern", "query", "url", "description", "prompt"] {
            guard let value = input[key] as? String, !value.isEmpty else { continue }
            let base = folder.path + "/"
            return value.hasPrefix(base) ? String(value.dropFirst(base.count)) : value
        }
        return ""
    }

    static func changes(_ response: Any?) -> [Step.Line] {
        guard let body = response as? [String: Any], let patch = body["structuredPatch"] as? [[String: Any]] else { return [] }
        // A new file has no previous version to compare with.
        if patch.isEmpty, body["type"] as? String == "create", let text = body["content"] as? String {
            return text.split(separator: "\n", omittingEmptySubsequences: false).prefix(limit).enumerated()
                .map { Step.Line(number: $0 + 1, kind: .added, text: String($1)) }
        }
        var result: [Step.Line] = []
        for hunk in patch {
            var old = hunk["oldStart"] as? Int ?? 1, new = hunk["newStart"] as? Int ?? 1
            for line in hunk["lines"] as? [String] ?? [] {
                let text = String(line.dropFirst())
                switch line.first {
                case "+": result.append(Step.Line(number: new, kind: .added, text: text)); new += 1
                case "-": result.append(Step.Line(number: old, kind: .removed, text: text)); old += 1
                case "\\": continue
                default: result.append(Step.Line(number: new, kind: .same, text: text)); old += 1; new += 1
                }
                if result.count == limit { return result }
            }
        }
        return result
    }
    private static let limit = 400

    static func output(_ response: Any?) -> String {
        if let text = response as? String { return text }
        guard let body = response as? [String: Any] else { return "" }
        let streams = ["stdout", "stderr"].compactMap { body[$0] as? String }.filter { !$0.isEmpty }
        if !streams.isEmpty { return streams.joined(separator: "\n") }
        return (body["file"] as? [String: Any])?["content"] as? String ?? body["content"] as? String ?? ""
    }
}

/// A permission that can be answered from here or from the terminal. The first answer wins.
struct PermissionRequest: Equatable {
    let ticket: String
    let tool: String
    let detail: String

    var summary: String { tool + ": " + (detail.split(whereSeparator: \.isNewline).first.map(String.init) ?? "") }

    /// Questions and plans have more answers than yes or no, so they stay in the terminal.
    init?(_ data: Data, ticket: String) {
        guard let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let tool = body["tool_name"] as? String,
              !["AskUserQuestion", "ExitPlanMode", "EnterPlanMode"].contains(tool) else { return nil }
        let input = body["tool_input"] as? [String: Any] ?? [:]
        self.ticket = ticket
        self.tool = tool
        // Everything that is about to be allowed must be visible.
        if let command = input["command"] as? String { detail = command } else {
            let data = try? JSONSerialization.data(withJSONObject: input, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            detail = String(decoding: data ?? Data(), as: UTF8.self)
        }
    }

    static func isResult(_ data: Data) -> Bool {
        let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return (body?["hook_event_name"] as? String)?.hasPrefix("PostToolUse") == true
    }

    func ended(with data: Data) -> Bool {
        guard Self.isResult(data), let other = PermissionRequest(data, ticket: "") else { return false }
        return other.tool == tool && other.detail == detail
    }

    static func answer(allow: Bool) -> Data {
        let decision: [String: Any] = allow ? ["behavior": "allow"] : ["behavior": "deny", "message": "The user denied this request."]
        return (try? JSONSerialization.data(withJSONObject: ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]])) ?? Data()
    }
}

import Foundation
import Observation

/// Who works in a session: the agent and the helpers it launches, with the files that each one touches.
/// The agent reports it while it works. Almena never asks the model for it.
@MainActor @Observable
final class Crew {
    enum Touch { case read, edited }

    struct Member: Identifiable, Equatable {
        /// Empty for the agent that you talk to.
        let id: String
        var name: String
        var task = ""
        var working = true
        /// What it does now, or the last thing it did.
        var action = ""
        var files: [String: Touch] = [:]
        /// The files it has open at this moment, by tool call.
        var now: [String: String] = [:]
    }

    private(set) var members: [Member] = []
    private let folder: String
    /// The agent can use the real path of a project that you opened through a link.
    private let real: String

    init(folder: URL) {
        self.folder = folder.standardizedFileURL.path
        real = folder.resolvingSymlinksInPath().path
    }

    var helpers: [Member] { members.filter { !$0.id.isEmpty } }
    /// Tasks given to a helper that has not said who it is yet.
    private var given: [(call: String, kind: String, task: String)] = []

    /// What was done to a file in this request, and whether somebody has it now.
    func touch(_ path: String) -> (kind: Touch, now: Bool)? {
        var found: Touch?, now = false
        for member in members {
            if let kind = member.files[path], found != .edited { found = kind }
            now = now || member.now.values.contains(path)
        }
        return found.map { ($0, now) }
    }

    func receive(_ data: Data) {
        guard let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let event = body["hook_event_name"] as? String else { return }
        let id = body["agent_id"] as? String ?? "", kind = body["agent_type"] as? String ?? ""
        let call = body["tool_use_id"] as? String ?? "", tool = body["tool_name"] as? String ?? ""
        let input = body["tool_input"] as? [String: Any] ?? [:]
        // The agent also has helpers for its own things. Those do not say what they are.
        if !id.isEmpty, kind.isEmpty, place(id) == nil { return }
        switch event {
        case "UserPromptSubmit" where id.isEmpty:
            members.removeAll { !$0.working || $0.id.isEmpty }
            members.insert(Member(id: "", name: ""), at: 0)
        case "SubagentStart": change(id, kind) { $0.working = true }
        case "SubagentStop": if place(id) != nil { change(id, kind) { $0.working = false; $0.now = [:] } }
        case "PreToolUse":
            if id.isEmpty, ["Agent", "Task"].contains(tool) {
                given.append((call, input["subagent_type"] as? String ?? "general-purpose", input["description"] as? String ?? ""))
            }
            let path = path(input), step = Step(id: call, tool: tool, detail: "")
            change(id, kind) { member in
                member.working = true
                member.action = path.map { ($0 as NSString).lastPathComponent } ?? (input["description"] ?? input["pattern"] ?? input["command"]) as? String ?? tool
                guard let path, step.kind == .read || step.kind == .edit else { return }
                member.now[call] = path
                if member.files[path] != .edited { member.files[path] = step.kind == .edit ? .edited : .read }
            }
        case "PostToolUse", "PostToolUseFailure":
            if let index = place(id) { members[index].now[call] = nil }
            if let index = given.firstIndex(where: { $0.call == call }) {
                let task = given.remove(at: index).task
                if let helper = (body["tool_response"] as? [String: Any])?["agentId"] as? String, let index = place(helper) { members[index].task = task }
            }
        case "Stop" where id.isEmpty: if let index = place("") { members[index].working = false; members[index].now = [:] }
        default: break
        }
    }

    /// After an interruption nobody says goodbye. Whoever goes on will show up with its next action.
    func settle() {
        for index in members.indices { members[index].working = false; members[index].now = [:] }
        given = []
    }

    private func place(_ id: String) -> Int? { members.firstIndex { $0.id == id } }

    private func change(_ id: String, _ kind: String, _ action: (inout Member) -> Void) {
        if place(id) == nil {
            var member = Member(id: id, name: kind)
            // With two of the same kind at once it could be either: its task will be known when it ends.
            let same = given.filter { $0.kind == kind }
            if same.count == 1 { member.task = same[0].task }
            if id.isEmpty { members.insert(member, at: 0) } else { members.append(member) }
        }
        if let index = place(id) { action(&members[index]) }
    }

    private func path(_ input: [String: Any]) -> String? {
        guard let path = (input["file_path"] ?? input["notebook_path"]) as? String, path.hasPrefix("/") else { return nil }
        let clean = URL(fileURLWithPath: path).standardizedFileURL.path
        return clean.hasPrefix(real + "/") ? folder + clean.dropFirst(real.count) : clean
    }
}

import Foundation

enum Activity: String, Codable {
    case idle, working, permission, question, failed, notice, finished

    /// The agent cannot continue without an answer.
    var blocks: Bool { self == .permission || self == .question }
    /// Lower goes first in the inbox.
    var urgency: Int {
        switch self {
        case .permission: return 0
        case .question: return 1
        case .failed: return 2
        case .notice: return 3
        case .finished: return 4
        case .working: return 5
        case .idle: return 6
        }
    }
    var title: String {
        switch self {
        case .idle: return L("Ready")
        case .working: return L("Working")
        case .permission: return L("Needs permission")
        case .question: return L("Waiting for your answer")
        case .failed: return L("Stopped by an error")
        case .notice: return L("Sent a notice")
        case .finished: return L("Finished its turn")
        }
    }
    var symbol: String {
        switch self {
        case .idle: return "circle"
        case .working: return "circle.dotted"
        case .permission: return "hand.raised.fill"
        case .question: return "questionmark.bubble.fill"
        case .failed: return "exclamationmark.triangle.fill"
        case .notice: return "bell.fill"
        case .finished: return "checkmark.circle.fill"
        }
    }
}

/// What a message from an agent means. Pure, so every transition can be tested.
struct AgentEvent: Equatable {
    var activity: Activity?
    var reason = ""
    var conversation: String?
    /// What the user has just asked.
    var prompt: String?
    var started = false
    /// Only counts while the agent looked busy: it repeats what a previous event already said.
    var onlyIfWorking = false

    static func claude(_ data: Data) -> AgentEvent? {
        guard let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = body["hook_event_name"] as? String else { return nil }
        func text(_ key: String) -> String { body[key] as? String ?? "" }
        var event = AgentEvent(conversation: body["session_id"] as? String)
        switch name {
        case "SessionStart":
            // Compacting happens in the middle of a turn.
            event.activity = text("source") == "compact" ? nil : .idle
        case "UserPromptSubmit":
            event.prompt = text("prompt")
            event.activity = .working
            event.started = true
        case "PostToolUse":
            event.activity = .working
        case "PermissionRequest":
            let tool = text("tool_name")
            let input = body["tool_input"] as? [String: Any] ?? [:]
            if tool == "AskUserQuestion" {
                event.activity = .question
                let questions = input["questions"] as? [[String: Any]] ?? []
                event.reason = questions.compactMap { $0["question"] as? String }.joined(separator: "\n")
            } else {
                event.activity = .permission
                let detail = ["command", "file_path", "url", "plan", "description"].lazy.compactMap { input[$0] as? String }.first
                event.reason = detail.map { "\(tool): \($0)" } ?? tool
            }
        case "Notification":
            event.reason = text("message")
            switch text("notification_type") {
            case "permission_prompt": event.activity = .permission; event.onlyIfWorking = true
            case "idle_prompt", "agent_needs_input": event.activity = .question; event.onlyIfWorking = true
            case "elicitation_dialog", "elicitation_url_dialog": event.activity = .question
            default: return nil
            }
        case "Stop":
            event.activity = .finished
            event.reason = text("last_assistant_message")
            event.started = true
        default: return nil
        }
        return event
    }

    static func codex(title: String, body: String) -> AgentEvent {
        let text = body.isEmpty ? title : body
        let activity: Activity
        if text.hasPrefix("Approval requested") || text.hasPrefix("Codex wants to edit") { activity = .permission }
        else if text.hasPrefix("Question requested") || text.hasPrefix("Plan mode prompt") { activity = .question }
        else { activity = .finished }
        return AgentEvent(activity: activity, reason: text, started: true)
    }
}

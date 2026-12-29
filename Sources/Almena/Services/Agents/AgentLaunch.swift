import Foundation

/// How each agent starts, resumes and tells Almena what it is doing.
/// Everything travels in this launch: the user's own configuration is never edited.
struct AgentLaunch: Equatable {
    var arguments: [String] = []
    var environment: [String: String] = [:]
    /// Text the agent cannot receive as an argument. The user inserts it from the toolbar.
    var pendingPrompt: String?

    static let eventsVariable = "ALMENA_EVENTS"

    static func make(kind: AgentKind, options: [String] = [], prompt: String? = nil,
                     conversation: String, resume: Bool = false, events: URL) -> Self {
        var launch = AgentLaunch()
        let text = prompt.flatMap { $0.isEmpty ? nil : $0 }
        switch kind {
        case .claude:
            launch.environment[eventsVariable] = events.path
            launch.arguments = ["--settings", hooks, resume ? "--resume" : "--session-id", conversation] + options
            if let text { launch.arguments += ["--", text] }
        case .codex:
            launch.arguments = (resume ? ["resume"] : []) + [
                "-c", "tui.notifications=true",
                "-c", "tui.notification_method=\"osc9\"",
                "-c", "tui.notification_condition=\"always\""
            ] + options
            if let text { launch.arguments += ["--", text] }
        case .other:
            launch.arguments = options
            launch.pendingPrompt = text
        }
        return launch
    }

    /// Writes the event to a private folder with an atomic rename. It never prints: some hooks
    /// add their output to the conversation.
    static let hookCommand = """
        [ -d "$\(eventsVariable)" ] || exit 0; f=$(mktemp "$\(eventsVariable)/.XXXXXX") && cat > "$f" \
        && mv "$f" "$\(eventsVariable)/e${f##*/}"; exit 0
        """

    static let hooks: String = {
        let handler: [String: Any] = ["hooks": [["type": "command", "command": hookCommand, "timeout": 5]]]
        let names = ["SessionStart", "UserPromptSubmit", "PostToolUse", "PermissionRequest", "Notification", "Stop"]
        let settings = ["hooks": Dictionary(uniqueKeysWithValues: names.map { ($0, [handler]) })]
        let data = try? JSONSerialization.data(withJSONObject: settings, options: [.sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data ?? Data("{}".utf8), as: UTF8.self)
    }()

    /// Splits options as a shell would, without running one.
    static func split(_ text: String) -> [String] {
        var words: [String] = [], word = "", quote: Character?, open = false, escaped = false
        for character in text {
            if escaped { word.append(character); escaped = false; continue }
            if character == "\\", quote != "'" { escaped = true; open = true; continue }
            if let current = quote {
                if character == current { quote = nil } else { word.append(character) }
            } else if character == "'" || character == "\"" {
                quote = character; open = true
            } else if character.isWhitespace {
                if open { words.append(word); word = ""; open = false }
            } else { word.append(character); open = true }
        }
        if open { words.append(word) }
        return words
    }
}

import Foundation

/// How much of the plan is used, as Claude Code tells its status line. Almena never asks for it.
struct UsageLimits: Equatable {
    struct Window: Equatable {
        let used: Double
        let renews: Date
    }
    /// The one of a few hours and the one of the week.
    var short: Window?
    var week: Window?
    /// How full the context of this conversation is.
    var context: Int?

    init(short: Window? = nil, week: Window? = nil, context: Int? = nil) {
        self.short = short
        self.week = week
        self.context = context
    }

    /// Nil if this is not a report of the status line.
    init?(_ data: Data) {
        guard let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any], body["hook_event_name"] == nil,
              let window = body["context_window"] as? [String: Any] else { return nil }
        func read(_ name: String) -> Window? {
            guard let item = (body["rate_limits"] as? [String: Any])?[name] as? [String: Any],
                  let used = (item["used_percentage"] as? NSNumber)?.doubleValue,
                  let renews = (item["resets_at"] as? NSNumber)?.doubleValue else { return nil }
            return Window(used: used, renews: Date(timeIntervalSince1970: renews))
        }
        self.init(short: read("five_hour"), week: read("seven_day"), context: (window["used_percentage"] as? NSNumber)?.intValue)
    }

    /// When the agent can work again: the last of the exhausted ones.
    func renewal(after now: Date = .now) -> Date? {
        [short, week].compactMap { $0 }.filter { $0.used >= 99 && $0.renews > now }.map(\.renews).max()
    }

    /// The hour that Codex writes: "try again at 6:34 PM". With a date it is too far away to wait for it.
    static func renewal(in text: String, after now: Date = .now, calendar: Calendar = .current) -> Date? {
        guard let match = text.firstMatch(of: #/try again at (\d{1,2}):(\d{2}) ?([AP])M/#),
              let hour = Int(match.1), let minute = Int(match.2), (1...12).contains(hour), minute < 60 else { return nil }
        return calendar.nextDate(after: now, matching: DateComponents(hour: hour % 12 + (match.3 == "P" ? 12 : 0), minute: minute, second: 0),
                                 matchingPolicy: .nextTime)
    }

    // MARK: Listening

    /// Passes the report to Almena and then runs the status line of the user, if there is one.
    static func command(own: String?) -> String {
        let save = """
            i=$(cat); d="$\(AgentLaunch.eventsVariable)"; if [ -d "$d" ]; then f=$(mktemp "$d/.XXXXXX") && printf %s "$i" > "$f" && mv "$f" "$d/s${f##*/.}"; fi
            """
        guard let own else { return save }
        return "\(save)\nprintf %s \"$i\" | {\n\(own)\n}"
    }

    /// The status line that Claude Code would use here. The nearest file wins, as it does there.
    static func statusLine(for folder: URL, home: URL) -> [String: Any]? {
        let project = folder.appendingPathComponent(".claude")
        for file in [project.appendingPathComponent("settings.local.json"), project.appendingPathComponent("settings.json"),
                     home.appendingPathComponent("settings.json")] {
            if let data = try? Data(contentsOf: file), let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let line = body["statusLine"] as? [String: Any] { return line }
        }
        return nil
    }

    static func setting(own: [String: Any]?) -> [String: Any] {
        var result = own ?? [:]
        result["type"] = "command"
        result["command"] = command(own: own?["command"] as? String)
        return result
    }
}

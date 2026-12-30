import Darwin
import Foundation

/// What a terminal is running right now, and where. It only asks macOS: it does not read the screen.
struct ForegroundProgram: Equatable {
    let kind: AgentKind
    let folder: URL

    /// `terminal` is the descriptor of the pseudo-terminal.
    init?(terminal: Int32) {
        guard terminal >= 0 else { return nil }
        let process = tcgetpgrp(terminal)
        guard process > 0, let kind = Self.kind(of: Self.arguments(process)), let folder = Self.folder(process) else { return nil }
        self.kind = kind
        self.folder = folder
    }

    /// Some agents are a program and others a script that Node runs.
    static func kind(of arguments: [String]) -> AgentKind? {
        guard let first = arguments.first else { return nil }
        let names = arguments.prefix(2).map { ($0 as NSString).lastPathComponent }
        if let kind = AgentKind(rawValue: names[0]), kind != .other { return kind }
        guard ["node", "bun"].contains((first as NSString).lastPathComponent), names.count > 1 else { return nil }
        return AgentKind(rawValue: names[1]).flatMap { $0 == .other ? nil : $0 }
    }

    static func arguments(_ process: pid_t) -> [String] {
        var name = [CTL_KERN, KERN_PROCARGS2, process], size = 0
        guard sysctl(&name, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var data = [UInt8](repeating: 0, count: size)
        guard sysctl(&name, 3, &data, &size, nil, 0) == 0, size > 4 else { return [] }
        let count = Int(data.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        // The path of the program, padding and then its arguments, each one ended with a zero.
        var rest = data[4..<size].drop { $0 != 0 }.drop { $0 == 0 }
        var found: [String] = []
        while found.count < min(count, 2), let end = rest.firstIndex(of: 0) {
            found.append(String(decoding: rest[..<end], as: UTF8.self))
            rest = rest[(end + 1)...]
        }
        return found
    }

    private static func folder(_ process: pid_t) -> URL? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(process, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return path.hasPrefix("/") ? URL(fileURLWithPath: path) : nil
    }
}

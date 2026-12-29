import AppKit
import Observation

/// Looks for a newer release on GitHub once a day. It downloads nothing and sends no user data.
@MainActor @Observable
final class UpdateChecker {
    struct Release: Decodable, Equatable {
        let tag_name: String
        let html_url: URL
    }
    enum Outcome { case current, available, unreachable }

    private(set) var available: Release?
    static var repository: String { Bundle.main.infoDictionary?["AlmenaRepository"] as? String ?? "" }
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    func checkDaily(defaults: UserDefaults = .standard) async {
        guard defaults.object(forKey: "updates") as? Bool ?? true else { return }
        let last = defaults.object(forKey: "lastUpdateCheck") as? Date ?? .distantPast
        guard Date.now.timeIntervalSince(last) > 86_400 else { return }
        if await check() != .unreachable { defaults.set(Date.now, forKey: "lastUpdateCheck") }
    }

    func check() async -> Outcome {
        guard !Self.repository.isEmpty,
              let url = URL(string: "https://api.github.com/repos/\(Self.repository)/releases/latest") else { return .unreachable }
        let session = URLSession(configuration: .ephemeral)
        guard let (data, response) = try? await session.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200,
              let release = try? JSONDecoder().decode(Release.self, from: data),
              release.html_url.scheme == "https", release.html_url.host == "github.com" else { return .unreachable }
        available = Self.isNewer(release.tag_name, than: Self.version) ? release : nil
        return available == nil ? .current : .available
    }

    nonisolated static func isNewer(_ tag: String, than version: String) -> Bool {
        func numbers(_ text: String) -> [Int] {
            text.drop { !$0.isNumber }.prefix { $0.isNumber || $0 == "." }.split(separator: ".").compactMap { Int($0) }
        }
        let a = numbers(tag), b = numbers(version)
        for index in 0..<max(a.count, b.count) {
            let left = index < a.count ? a[index] : 0, right = index < b.count ? b[index] : 0
            if left != right { return left > right }
        }
        return false
    }
}

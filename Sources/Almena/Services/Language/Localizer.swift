import Foundation
import Observation

/// Interface texts. The key is the English text, so a missing translation still reads well.
/// To add a language, drop `Resources/Languages/<code>.json`: it appears in Settings by itself.
@Observable
final class Localizer: @unchecked Sendable {
    static let shared = Localizer()

    struct Language: Identifiable, Hashable {
        let id: String
        var name: String {
            let own = Locale(identifier: id)
            return (own.localizedString(forLanguageCode: id) ?? id).capitalized(with: own)
        }
    }

    private(set) var code = "en"
    private(set) var table: [String: String] = [:]
    let languages: [Language]
    /// The chosen language with the region of the Mac, which decides the clock and the order of dates.
    var locale: Locale {
        guard let region = Locale.current.region?.identifier else { return Locale(identifier: code) }
        return Locale(identifier: "\(code)_\(region)")
    }
    @ObservationIgnored private let files: [String: URL]

    init(folder: URL? = Localizer.bundledFolder, preferred: [String] = Locale.preferredLanguages,
         choice: String? = UserDefaults.standard.string(forKey: "language")) {
        let found = folder.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
        var files: [String: URL] = [:]
        for file in found where file.pathExtension == "json" { files[file.deletingPathExtension().lastPathComponent] = file }
        self.files = files
        languages = Set(files.keys).union(["en"]).sorted().map(Language.init)
        use(choice, preferred: preferred)
    }

    static var bundledFolder: URL? { Resources.bundle.url(forResource: "Languages", withExtension: nil) }

    /// `nil` or an unknown code follows the languages of macOS.
    func use(_ choice: String?, preferred: [String] = Locale.preferredLanguages) {
        let known = Set(languages.map(\.id))
        let system = preferred.lazy.map { String($0.prefix { $0 != "-" }) }.first { known.contains($0) }
        let next = choice.flatMap { known.contains($0) ? $0 : nil } ?? system ?? "en"
        table = Self.read(files[next])
        code = next
    }

    static func read(_ file: URL?) -> [String: String] {
        guard let file, let data = try? Data(contentsOf: file) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }
}

func L(_ key: String, _ values: String...) -> String {
    var text = Localizer.shared.table[key] ?? key
    for (index, value) in values.enumerated().reversed() {
        text = text.replacingOccurrences(of: "{\(index)}", with: value)
    }
    return text
}

enum Resources {
    static let bundle = Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main : Bundle.module
}

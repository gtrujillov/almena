import Foundation

struct TaskDraft {
    var program: Program
    var folder: URL
    var prompt = ""
    var name = ""
    var separate = false

    /// The first words of the request name the session when the user does not.
    var title: String {
        let own = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !own.isEmpty { return own }
        let line = prompt.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        var result = ""
        for word in line.split(separator: " ").prefix(6) where result.count + word.count < 36 {
            result += (result.isEmpty ? "" : " ") + word
        }
        result = result.trimmingCharacters(in: CharacterSet(charactersIn: "#*-. ,:"))
        return result.isEmpty ? program.name : result
    }
}

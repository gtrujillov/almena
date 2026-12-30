import SwiftUI

struct LanguagePicker: View {
    @Binding var choice: String
    var body: some View {
        Picker(L("Language"), selection: $choice) {
            Text(L("Same as macOS")).tag("")
            ForEach(Localizer.shared.languages) { Text($0.name).tag($0.id) }
        }
        .onChange(of: choice) { Localizer.shared.apply(choice) }
    }
}

extension Localizer {
    func apply(_ choice: String) {
        // The language of the standard macOS menus is decided when the app opens.
        if choice.isEmpty { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
        else { UserDefaults.standard.set([choice], forKey: "AppleLanguages") }
        use(choice)
    }
}

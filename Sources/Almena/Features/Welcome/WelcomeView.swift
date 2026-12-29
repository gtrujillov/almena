import SwiftUI

struct WelcomeView: View {
    let work: Workspace
    let palette: Palette
    let done: () -> Void
    @AppStorage("language") private var language = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top) {
                AlmenaMark(color: palette.tint, lit: true).frame(width: 64, height: 64)
                Spacer()
                LanguagePicker(choice: $language).labelsHidden().fixedSize()
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Your agents work. You decide.")).font(.largeTitle.weight(.semibold))
                Text(L("Almena shows who needs you, why, and lets you answer without leaving the keyboard."))
                    .font(.title3).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 14) {
                step("command", work.agents.agents.isEmpty ? L("No agents found yet")
                        : work.agents.agents.map(\.name).formatted(.list(type: .and).locale(Localizer.shared.locale)),
                     work.agents.agents.isEmpty ? L("Install one, or add it in Settings → Agents.") : L("Ready to use with your own account."))
                step("bell", L("Notices only when they matter"), L("macOS will ask for permission when you start your first agent."))
                step("lock", L("Everything stays on your Mac"), L("No account and no analytics. Each agent connects as it always does."))
            }
            HStack {
                Button(L("Explore on my own")) { done(); work.sheet = nil }
                Spacer()
                Button(L("Open a project…")) {
                    done()
                    work.afterSheet { work.chooseFolder() }
                }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }.controlSize(.large)
        }
        .padding(32)
        .interactiveDismissDisabled()
    }

    private func step(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(palette.tint).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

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

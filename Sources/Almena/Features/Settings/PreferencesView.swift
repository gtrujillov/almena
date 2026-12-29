import SwiftUI

struct PreferencesView: View {
    let agents: AgentCatalog
    let updates: UpdateChecker

    var body: some View {
        TabView {
            GeneralSettings(updates: updates).tabItem { Label(L("General"), systemImage: "gearshape") }
            AppearanceSettings().tabItem { Label(L("Appearance"), systemImage: "paintpalette") }
            AgentSettings(agents: agents).tabItem { Label(L("Agents"), systemImage: "command") }
            ShortcutSettings().tabItem { Label(L("Shortcuts"), systemImage: "keyboard") }
        }
        .frame(width: 540, height: 540)
        .environment(\.locale, Localizer.shared.locale)
    }
}

private struct GeneralSettings: View {
    let updates: UpdateChecker
    @AppStorage("language") private var language = ""
    @AppStorage("notifications") private var notifications = true
    @AppStorage("notificationSound") private var sound = true
    @AppStorage("updates") private var automatic = true
    @State private var outcome: UpdateChecker.Outcome?
    @State private var checking = false

    var body: some View {
        Form {
            Section {
                LanguagePicker(choice: $language)
            } footer: { Text(L("The standard macOS menus change when you reopen the app.")) }
            Section(L("Notices")) {
                Toggle(L("Tell me when an agent needs me"), isOn: $notifications)
                Toggle(L("Play a sound"), isOn: $sound).disabled(!notifications)
            }
            Section(L("Updates")) {
                Toggle(L("Look for new versions once a day"), isOn: $automatic)
                HStack {
                    Text(L("Version {0}", UpdateChecker.version))
                    Spacer()
                    if let release = updates.available {
                        Link(L("Download {0}", release.tag_name), destination: release.html_url)
                    } else if let outcome {
                        Text(outcome == .current ? L("You are up to date") : L("Could not check")).foregroundStyle(.secondary)
                    }
                    Button(L("Check now")) {
                        checking = true
                        Task { outcome = await updates.check(); checking = false }
                    }.disabled(checking)
                }
            }
        }.formStyle(.grouped)
    }
}

private struct AgentSettings: View {
    let agents: AgentCatalog
    @State private var issue: String?
    @State private var found: Int?
    @AppStorage("autoChecks") private var autoChecks = true
    @AppStorage("conversations") private var conversations = true

    var body: some View {
        Form {
            Section {
                ForEach(agents.agents) { AgentRow(agent: $0, agents: agents) }
                HStack {
                    Button(L("Add program…")) {
                        let panel = NSOpenPanel()
                        panel.prompt = L("Add agent")
                        panel.showsHiddenFiles = true
                        panel.directoryURL = URL(fileURLWithPath: "/opt/homebrew/bin")
                        guard panel.runModal() == .OK, let url = panel.url else { return }
                        do { try agents.add(url) } catch { issue = error.localizedDescription }
                    }
                    Button(L("Find installed agents")) {
                        found = agents.discover()
                        if found != 0 { agents.persist() }
                    }
                    if found == 0 { Text(L("Nothing new")).foregroundStyle(.secondary) }
                }
                Toggle(L("Improve how Claude Code looks in the terminal"), isOn: $conversations)
                    .help(L("Both views show the same session. Change between them at any time."))
                Toggle(L("Run the checks when an agent finishes"), isOn: $autoChecks)
                    .help(L("They run your commands on what the agent wrote, with your permissions."))
            } footer: {
                Text(L("Add only programs you trust: they run with your permissions. Options are added each time the agent starts, for example --model."))
            }
        }
        .formStyle(.grouped)
        .alert(L("Could not add the agent"), isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })) {
            Button(L("OK")) { issue = nil }
        } message: { Text(issue ?? "") }
    }
}

private struct AgentRow: View {
    let agent: Program
    let agents: AgentCatalog
    @State private var options = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading) {
                    Text(agent.name)
                    Text(agent.id).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                }
                Spacer()
                Button { agents.remove(agent) } label: { Image(systemName: "minus.circle") }
                    .buttonStyle(.plain).help(L("Remove from Almena"))
                    .accessibilityLabel(L("Remove {0}", agent.name))
            }
            TextField(L("Options"), text: $options, prompt: Text(L("Options, separated by spaces")))
                .labelsHidden().font(.system(.callout, design: .monospaced)).disableAutocorrection(true)
                .onChange(of: options) { agents.set(options: options, for: agent) }
        }
        .onAppear { options = agents.options(for: agent) }
    }
}

private struct ShortcutSettings: View {
    @State private var recording: Command?
    @State private var issue: String?
    @State private var monitor: Any?

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
    }

    private func record(_ command: Command) {
        stop()
        issue = nil
        recording = command
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil }
            guard let shortcut = Shortcut(event) else {
                issue = L("Use ⌘, or ⌃ and ⌥ together, with another key.")
                return nil
            }
            switch ShortcutStore.shared.set(shortcut, for: command) {
            case .reserved: issue = L("{0} is reserved.", shortcut.label)
            case .used(let other): issue = L("{0} is already used by “{1}”.", shortcut.label, other.title)
            case nil: issue = nil; stop()
            }
            return nil
        }
    }

    var body: some View {
        Form {
            Section {
                Text(issue ?? L("Select a shortcut and press the new keys. Esc cancels."))
                    .foregroundStyle(issue == nil ? .secondary : .primary)
                Button(L("Restore all")) { ShortcutStore.shared.reset(); issue = nil }
                    .disabled(ShortcutStore.shared.custom.isEmpty)
            }
            ForEach(Command.Group.allCases, id: \.self) { group in
                Section(group.title) {
                    ForEach(Command.allCases.filter { $0.group == group }) { command in
                        HStack {
                            Text(command.title)
                            Spacer()
                            Button(recording == command ? L("Press keys…") : ShortcutStore.shared[command].label) { record(command) }
                                .accessibilityLabel(L("Shortcut for {0}", command.title))
                                .accessibilityValue(ShortcutStore.shared[command].label)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped).onDisappear(perform: stop)
    }
}

struct AppearanceSettings: View {
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("theme") private var theme = Theme.almena
    @AppStorage("typeSize") private var size = 14
    @AppStorage("typeface") private var typeface = Typeface.system
    @AppStorage("sidebarMode") private var sidebar = SidebarMode.automatic
    @AppStorage("metaKey") private var metaKey = false
    @AppStorage("compact") private var compact = false
    @AppStorage(Companion.key) private var companion = Companion.dots
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Form {
            Section {
                Picker(L("Mode"), selection: $appearance) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.name).tag($0) }
                }.pickerStyle(.segmented)
                HStack(spacing: 12) {
                    ForEach(Theme.allCases, id: \.self) { item in
                        let palette = item.palette(scheme)
                        Button { theme = item } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(">_").font(.system(.title3, design: .monospaced).bold())
                                    Spacer()
                                    if theme == item { Image(systemName: "checkmark.circle.fill") }
                                }.foregroundStyle(palette.tint)
                                Text(item.name).foregroundStyle(Color(nsColor: NSColor(rgb: palette.ink)))
                            }.padding(12)
                                .background(palette.canvas, in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(theme == item ? palette.tint : .secondary.opacity(0.25),
                                                  lineWidth: theme == item ? 2 : 1))
                        }.buttonStyle(.plain)
                            .accessibilityLabel(item.name)
                            .accessibilityAddTraits(theme == item ? .isSelected : [])
                    }
                }
            }
            Section {
                Picker(L("While an agent works"), selection: $companion) {
                    ForEach(Companion.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                if companion != .dots {
                    CompanionView(companion: companion, palette: theme.palette(scheme), height: 64)
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .background(theme.palette(scheme).canvas, in: RoundedRectangle(cornerRadius: 10))
                }
            } footer: { Text(L("It appears in the improved view of Claude Code.")) }
            Section(L("Terminal")) {
                Picker(L("Typeface"), selection: $typeface) {
                    ForEach(Typeface.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Stepper(L("Text size · {0} pt", String(size)), value: $size, in: 10...28)
                Toggle(L("Use ⌥ as the Meta key"), isOn: $metaKey)
                    .help(L("Leave it off to type symbols such as @ or | on keyboards that need ⌥."))
            }
            Section {
                Picker(L("Sidebar"), selection: $sidebar) {
                    ForEach(SidebarMode.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                Toggle(L("Smaller margins"), isOn: $compact)
            } footer: {
                Text(L("In automatic mode, the sidebar appears with the second session."))
            }
        }
        .formStyle(.grouped)
        .tint(theme.palette(scheme).tint)
        .preferredColorScheme(appearance.scheme)
    }
}

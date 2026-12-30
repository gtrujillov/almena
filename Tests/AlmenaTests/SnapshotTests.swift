import AppKit
import SwiftUI
import Testing
@testable import Almena

private let destination = ProcessInfo.processInfo.environment["ALMENA_SNAPSHOTS"]

private final class Nothing: AgentStoring, WorkspaceStoring {
    func load() -> [String]? { nil }
    func save(_ paths: [String]) {}
    func options() -> [String: String] { [:] }
    func save(options: [String: String]) {}
    func load() -> SavedWorkspace? { nil }
    func save(_ workspace: SavedWorkspace) {}
}

@MainActor private struct Silent: WorkspaceInteraction {
    func selectFolder(startingAt folder: URL) -> URL? { nil }
    func selectDocument(startingAt folder: URL) -> URL? { nil }
    func confirm(_ title: String, _ detail: String, action: String) -> Bool { true }
}

private func talkExample(_ spanish: Bool, _ project: URL) -> [[String: Any]] {
    func tool(_ id: String, _ name: String, _ input: [String: Any], _ output: String) -> [[String: Any]] {
        [["hook_event_name": "PreToolUse", "tool_use_id": id, "tool_name": name, "tool_input": input],
         ["hook_event_name": "PostToolUse", "tool_use_id": id, "tool_name": name, "tool_input": input, "tool_response": ["stdout": output]]]
    }
    let cart = project.appendingPathComponent("cart.ts").path
    let start: [String: Any] = ["hook_event_name": "UserPromptSubmit", "prompt": spanish ? "Añade un descuento al carrito y evita los totales negativos."
        : "Add a discount to the cart and prevent negative totals."]
    let first: [String: Any] = ["hook_event_name": "MessageDisplay", "message_id": "1", "index": 0,
        "delta": spanish ? "Miro cómo se calcula el total antes de cambiarlo." : "I will look at how the total is calculated before changing it."]
    let last: [String: Any] = ["hook_event_name": "MessageDisplay", "message_id": "2", "index": 0, "delta": spanish
        ? "El carrito ya admite un descuento y el total **nunca baja de cero**.\n\n- `total()` multiplica cada precio por su cantidad\n- El descuento se resta al final\n\n```ts\nreturn Math.max(0, sum - this.discount)\n```\n\n¿Quieres que el descuento también pueda ser un porcentaje?"
        : "The cart now accepts a discount and the total **never goes below zero**.\n\n- `total()` multiplies each price by its quantity\n- The discount is subtracted at the end\n\n```ts\nreturn Math.max(0, sum - this.discount)\n```\n\nShould the discount also accept a percentage?"]
    var events = [start, first]
    events += tool("a", "Read", ["file_path": cart], "")
    events += tool("b", "Grep", ["pattern": "total()"], "")
    events += [["hook_event_name": "PreToolUse", "tool_use_id": "c", "tool_name": "Edit", "tool_input": ["file_path": cart]],
               ["hook_event_name": "PostToolUse", "tool_use_id": "c", "tool_response": ["structuredPatch": [["oldStart": 2, "newStart": 2, "lines":
                   ["   items: Item[] = [];", "+  discount = 0;", " ", "   total(): number {", "-    return this.items.reduce((all, one) => all + one.price, 0);",
                    "+    const sum = this.items.reduce((all, one) => all + one.price * one.quantity, 0);", "+    return Math.max(0, sum - this.discount);", "   }"]]]]]]
    events += tool("d", "Bash", ["command": "npm test"], "✓ cart.test.ts (3)\n3 tests passed")
    return events + [last]
}

/// Draws the documentation images: ALMENA_SNAPSHOTS=docs/assets swift test --filter snapshots
@MainActor @Test(.enabled(if: destination != nil)) func snapshots() async throws {
    let folder = URL(fileURLWithPath: try #require(destination))
    NSApplication.shared.setActivationPolicy(.accessory)
    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    // A short path, because it appears in the images.
    let project = URL(fileURLWithPath: "/Users/Shared/aurora")
    try #require(!FileManager.default.fileExists(atPath: project.path))
    defer { try? FileManager.default.removeItem(at: project) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = project.appendingPathComponent("cart.ts")
    let git = Git()
    try "export class Cart {\n  items: Item[] = [];\n\n  total(): number {\n    return this.items.reduce((all, one) => all + one.price, 0);\n  }\n}\n"
        .write(to: file, atomically: true, encoding: .utf8)
    try "sleep 1; echo '3 tests passed'\n".write(to: project.appendingPathComponent("test.sh"), atomically: true, encoding: .utf8)
    try "echo 'cart.ts:7: line too long'; exit 1\n".write(to: project.appendingPathComponent("lint.sh"), atomically: true, encoding: .utf8)
    try "".write(to: project.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
    let tests = project.appendingPathComponent("cart.test.ts")
    try "test(\"total\", () => {\n  expect(cart.total()).toBe(30);\n  expect(new Cart().total()).toBe(0);\n});\n".write(to: tests, atomically: true, encoding: .utf8)
    ShellEnvironment.shared.load(["PATH": "/usr/bin:/bin"])
    for command in [["init", "-q", "-b", "main"], ["config", "user.email", "demo@example.org"], ["config", "user.name", "Demo"],
                    ["add", "."], ["commit", "-qm", "start"]] { try await git.run(command, in: project) }
    try "export class Cart {\n  items: Item[] = [];\n  discount = 0;\n\n  total(): number {\n    const sum = this.items.reduce((all, one) => all + one.price * one.quantity, 0);\n    return Math.max(0, sum - this.discount);\n  }\n}\n"
        .write(to: file, atomically: true, encoding: .utf8)

    try "test(\"total\", () => {\n  expect(cart.total()).toBe(30);\n});\n".write(to: tests, atomically: true, encoding: .utf8)

    // Stand-ins that only wait: their names and states are what appears.
    for name in ["claude", "codex"] {
        let file = root.appendingPathComponent(name)
        try "#!/bin/sh\nstty -echo\nexec sleep 600\n".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    }
    func agent(_ name: String, _ program: String) -> Program { Program(name: name, executable: root.appendingPathComponent(program)) }
    let defaults = UserDefaults(suiteName: "almena.snapshots")!
    for (language, scheme) in [("en", ColorScheme.dark), ("es", .dark), ("en", .light)] {
        Localizer.shared.use(language)
        let work = Workspace(agents: AgentCatalog(store: Nothing(), presets: AgentPreset.bundled()), library: PromptLibrary(defaults: defaults),
                             interaction: Silent(), defaults: defaults, store: Nothing())
        UserDefaults.standard.set(true, forKey: "welcomed")
        let spanish = language == "es"
        let names = spanish ? ["Descuento del carrito", "Pruebas de pago", "Actualizar la API"] : ["Cart discount", "Payment tests", "Update the API"]
        for (index, name) in names.enumerated() {
            work.add(index == 1 ? agent("Codex", "codex") : agent("Claude Code", "claude"), in: project, name: name)
        }
        work.add(.shell, in: project)
        work.select(work.sessions[0])
        // The task begins before the changes that appear on screen.
        try await git.run(["stash", "-q"], in: project)
        await work.sessions[0].history.mark(spanish ? "Añade un descuento al carrito" : "Add a discount to the cart").value
        try await git.run(["stash", "pop", "-q"], in: project)
        work.set(ProjectLook(folder: project, emoji: "🛒", color: .teal, pinned: true))
        work.set(ProjectLook(folder: URL(fileURLWithPath: "/Users/Shared"), name: spanish ? "Web pública" : "Public site", color: .violet, pinned: true))
        let suffix = "\(language)-\(scheme == .dark ? "dark" : "light")"
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 780),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        let host = NSHostingController(rootView: Desktop(work: work).environment(\.colorScheme, scheme)
            .environment(\.locale, Localizer.shared.locale).frame(width: 1240, height: 740))
        host.sceneBridgingOptions = [.toolbars]
        window.contentViewController = host
        window.toolbarStyle = .unifiedCompact
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(700))
        work.sessions[1].receive(AgentEvent(activity: .permission, reason: "Bash: npm run test:payments"), watched: false)
        work.sessions[2].receive(AgentEvent(activity: .finished, reason: spanish
            ? "He migrado los 14 puntos de acceso a la versión 3. Las pruebas pasan. ¿Quito también el cliente antiguo?"
            : "I moved the 14 endpoints to version 3. The tests pass. Should I remove the old client too?"), watched: false)
        work.sessions[0].receive(AgentEvent(activity: .working), watched: true)
        let request = spanish ? "Añade un descuento al carrito y cubre los casos límite con pruebas."
            : "Add a discount to the cart and cover the edge cases with tests."
        let steps = spanish ? ["Leo cart.ts y sus pruebas", "Añado discount y evito totales negativos", "Escribo tres pruebas nuevas"]
            : ["Read cart.ts and its tests", "Add discount and prevent negative totals", "Write three new tests"]
        work.sessions[0].terminal.feed(text: "\u{1b}[1m> \(request)\u{1b}[0m\r\n\r\n"
            + steps.enumerated().map { "\u{1b}[\($0 < 2 ? "32m✓" : "34m●")\u{1b}[0m \($1)\r\n" }.joined())
        for event in talkExample(spanish, project).dropLast() { work.sessions[0].talk.receive(try JSONSerialization.data(withJSONObject: event)) }
        for (event, more) in [
            ("UserPromptSubmit", [:]),
            ("PreToolUse", ["tool_use_id": "h", "tool_name": "Agent", "tool_input": ["subagent_type": "Explore", "description": spanish ? "Buscar los descuentos" : "Look for discounts"]]),
            ("SubagentStart", ["agent_id": "a", "agent_type": "Explore"]),
            ("PreToolUse", ["agent_id": "a", "agent_type": "Explore", "tool_use_id": "r", "tool_name": "Read", "tool_input": ["file_path": project.path + "/package.json"]]),
            ("PreToolUse", ["tool_use_id": "e", "tool_name": "Edit", "tool_input": ["file_path": file.path]])
        ] as [(String, [String: Any])] {
            work.sessions[0].crew.receive(try JSONSerialization.data(withJSONObject: more.merging(["hook_event_name": event]) { old, _ in old }))
        }
        let trail = work.sessions[0].trail
        for (tool, input) in [("Grep", ["pattern": "total()"]), ("Read", ["file_path": file.path]), ("Read", ["file_path": project.path + "/package.json"]),
                              ("Edit", ["file_path": file.path]), ("Bash", ["command": "sh test.sh"]), ("Edit", ["file_path": tests.path])] {
            trail.receive(try JSONSerialization.data(withJSONObject: ["hook_event_name": "PostToolUse", "tool_name": tool, "tool_input": input]),
                          said: tool != "Edit" ? nil : input["file_path"] == file.path
                              ? (spanish ? "El total no tiene en cuenta el descuento, así que lo resto al final." : "The total ignores the discount, so I subtract it at the end.")
                              : (spanish ? "Ajusto la prueba al nuevo cálculo." : "I adjust the test to the new calculation."))
        }
        let knowledge = work.knowledge(of: work.sessions[0])
        await knowledge.load()
        let words = UUID(), own = work.sessions[0].id
        knowledge.explain(work.sessions[0].id, spanish ? "El total sumaba precios sin la cantidad ni el descuento." : "The total added prices without quantity or discount.", files: ["cart.ts"])
        knowledge.explain(words, spanish ? "Un carrito vacío debe sumar 0: Pagos lo da por hecho." : "An empty cart must be 0: Payments relies on it.", files: ["cart.test.ts"])
        knowledge.mark("cart.ts", print: await Knowledge.prints(["cart.ts"], in: knowledge.root)["cart.ts"])
        defer {
            for id in [words, own] { knowledge.explain(id, "", files: []) }
            knowledge.mark("cart.ts", print: nil)
        }
        let proof = work.sessions[0].verification
        proof.replace([Criterion("sh test.sh", runs: true), Criterion("sh lint.sh", runs: true),
                       Criterion(spanish ? "El total nunca baja de cero" : "The total never goes below zero")])
        await proof.check().value
        proof.mark(proof.agreement.criteria[2], true)
        work.sessions[0].receive(try JSONSerialization.data(withJSONObject: ["context_window": ["used_percentage": 43], "rate_limits": [
            "five_hour": ["used_percentage": 62, "resets_at": Date.now.timeIntervalSince1970 + 5_400],
            "seven_day": ["used_percentage": 31, "resets_at": Date.now.timeIntervalSince1970 + 260_000]
        ]]), ticket: nil)
        work.reviewing = true
        await work.sessions[0].examine()
        try await Task.sleep(for: .milliseconds(1_200))
        // The window of another language saves its words when it closes.
        for old in knowledge.book?.pages.explanations ?? [] where old.id != words && old.id != own { knowledge.explain(old.id, "", files: []) }
        try await Task.sleep(for: .milliseconds(200))
        try save(window, to: folder.appendingPathComponent("workspace-\(suffix).png"))
        work.reviewing = false
        try await Task.sleep(for: .milliseconds(900))
        try save(window, to: folder.appendingPathComponent("files-\(suffix).png"))
        work.sessions[0].flowing = true
        try await Task.sleep(for: .milliseconds(2_000))
        try save(window, to: folder.appendingPathComponent("flowing-\(suffix).png"))
        work.sessions[0].flowing = false
        work.sheet = .editor(try Document(url: file))
        try await Task.sleep(for: .milliseconds(900))
        if let sheet = window.attachedSheet { try save(sheet, to: folder.appendingPathComponent("editor-\(suffix).png")) }
        work.sheet = nil
        try await Task.sleep(for: .milliseconds(600))
        work.reviewing = true
        let asked = spanish ? ["Añade un descuento al carrito", "Evita los totales negativos", "Escribe las pruebas"]
            : ["Add a discount to the cart", "Prevent negative totals", "Write the tests"]
        for (index, text) in asked.enumerated().dropFirst() {
            try "step \(index)\n".write(to: project.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
            await work.sessions[0].history.mark(text).value
        }
        try FileManager.default.removeItem(at: project.appendingPathComponent("notes.txt"))
        let palette = Theme.almena.palette(scheme)
        let style = TerminalStyle(palette: palette, typeface: .system, size: 14, metaKey: false)
        var draft = TaskDraft(program: work.agents.agents.first ?? agent("Claude Code", "claude"), folder: project)
        draft.prompt = spanish ? "Añade un descuento al carrito y cubre los casos límite con pruebas." : "Add a discount to the cart and cover the edge cases with tests."
        draft.criteria = [Criterion("npm test"), Criterion(spanish ? "El total nunca baja de cero" : "The total never goes below zero")]
        let example = Session(agent("Claude Code", "claude"), folder: project, name: names[0])
        for event in talkExample(spanish, project) { example.talk.receive(try JSONSerialization.data(withJSONObject: event)) }
        func start(_ session: Session) async throws {
            session.launch()
            session.receive(try JSONSerialization.data(withJSONObject: ["hook_event_name": "SessionStart"]), ticket: nil)
            try await Task.sleep(for: .milliseconds(100))
        }
        try await start(example)
        example.receive(AgentEvent(activity: .finished), watched: true)
        let asking = Session(agent("Claude Code", "claude"), folder: project, name: names[0])
        for event in talkExample(spanish, project).prefix(6) { asking.talk.receive(try JSONSerialization.data(withJSONObject: event)) }
        try await start(asking)
        asking.receive(try JSONSerialization.data(withJSONObject: ["hook_event_name": "PermissionRequest", "tool_name": "Bash", "tool_input": ["command": "npm run test:payments"]]), ticket: "demo")
        asking.active = true
        let stopped = Session(agent("Claude Code", "claude"), folder: project, name: names[0])
        for event in talkExample(spanish, project).prefix(4) { stopped.talk.receive(try JSONSerialization.data(withJSONObject: event)) }
        try await start(stopped)
        stopped.receive(try JSONSerialization.data(withJSONObject: ["context_window": ["used_percentage": 71], "rate_limits": [
            "five_hour": ["used_percentage": 100, "resets_at": Date.now.timeIntervalSince1970 + 1_800]]]), ticket: nil)
        stopped.receive(AgentEvent(activity: .limited, reason: "You've hit your limit"), watched: true)
        stopped.searching = true
        var apart = draft
        apart.separate = true
        apart.setup = "npm install"
        let companions = UserDefaults(suiteName: "almena.snapshots.companion")!
        companions.set(Companion.skater.rawValue, forKey: Companion.key)
        let views: [(String, CGSize, AnyView)] = [
            ("permission", CGSize(width: 860, height: 620), AnyView(ConsoleView(session: asking, work: work, style: style))),
            ("limit", CGSize(width: 860, height: 420), AnyView(ConsoleView(session: stopped, work: work, style: style))),
            ("console", CGSize(width: 860, height: 760), AnyView(ConsoleView(session: example, work: work, style: style))),
            ("inbox", CGSize(width: 780, height: 460), AnyView(InboxView(work: work, style: style))),
            ("palette", CGSize(width: 600, height: 460), AnyView(CommandPalette(work: work, palette: palette))),
            ("task", CGSize(width: 660, height: 520), AnyView(TaskComposer(work: work, draft: draft, style: style))),
            ("apart", CGSize(width: 660, height: 600), AnyView(TaskComposer(work: work, draft: apart, style: style))),
            ("moments", CGSize(width: 360, height: 220), AnyView(MomentList(history: work.sessions[0].history, chosen: .constant(.moment(work.sessions[0].history.moments[1]))) {})),
            ("report", CGSize(width: 640, height: 460), AnyView(ReportView(session: work.sessions[0], work: work, style: style))),
            ("shortcuts", CGSize(width: 700, height: 590), AnyView(ShortcutSheet())),
            ("spinner", CGSize(width: 300, height: 60), AnyView(Spinner(since: .now.addingTimeInterval(-4), style: style, visible: true)
                .defaultAppStorage(companions).font(style.font()))),
            ("looks", CGSize(width: 540, height: 620), AnyView(AppearanceSettings().defaultAppStorage(companions))),
            ("project", CGSize(width: 440, height: 480), AnyView(ProjectDetails(folder: project, work: work))),
            ("settings", CGSize(width: 540, height: 540), AnyView(PreferencesView(agents: work.agents, updates: UpdateChecker())))
        ]
        for (name, size, view) in views {
            let small = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            small.appearance = window.appearance
            small.isReleasedWhenClosed = false
            small.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height).background(palette.canvas)
                .tint(palette.tint).environment(\.colorScheme, scheme).environment(\.locale, Localizer.shared.locale))
            small.orderFrontRegardless()
            try await Task.sleep(for: .milliseconds(name == "report" ? 1_500 : 350))
            try save(small, to: folder.appendingPathComponent("\(name)-\(suffix).png"))
            if name == "permission" {
                // The real keyboard.
                small.makeKey()
                try await Task.sleep(for: .milliseconds(500))
                NSApp.activate(ignoringOtherApps: true)
                let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: small.windowNumber,
                                                        context: nil, characters: "y", charactersIgnoringModifiers: "y", isARepeat: false, keyCode: 16))
                small.sendEvent(key)
                try await Task.sleep(for: .milliseconds(200))
                #expect(asking.request == nil && asking.activity == .working)
            }
            small.close()
        }
        (work.sessions + [example, asking, stopped]).forEach { $0.stop(); $0.history.forget() }
        window.close()
    }
}

/// An app may capture its own windows without screen recording permission. Drawing the view
/// is not enough: the terminal and the toolbar are composed by the system.
@MainActor func save(_ window: NSWindow, to file: URL) throws {
    typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    let symbol = try #require(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"))
    let capture = unsafeBitCast(symbol, to: Capture.self)
    // Only this window, without its shadow, at full resolution.
    let image = try #require(capture(.null, 1 << 3, UInt32(window.windowNumber), 1 | 1 << 3)?.takeRetainedValue())
    try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: file)
}

/// Several moments of each companion, to look at how they move.
@MainActor @Test(.enabled(if: destination != nil)) func snapshotsOfTheCompanions() throws {
    let folder = URL(fileURLWithPath: try #require(destination)), palette = Theme.almena.palette(.dark)
    let sheet = VStack(spacing: 6) {
        ForEach(Companion.allCases.filter { $0 != .dots }, id: \.self) { companion in
            HStack(spacing: 6) {
                ForEach(0..<10, id: \.self) { index in
                    Canvas { Stage(canvas: $0, size: $1, palette: palette).draw(companion, at: Double(index) / 10) }
                        .frame(width: 170, height: 100).background(palette.sidebar)
                }
            }
        }
    }.padding(8).background(palette.canvas)
    let image = try #require(ImageRenderer(content: sheet).cgImage)
    let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    try data.write(to: folder.appendingPathComponent("companions.png"))
}

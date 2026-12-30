import AppKit
import CodeFacts
import SwiftUI
import Testing
@testable import Almena

private final class Here {}
private let helper = IndexHelper(program: Bundle(for: Here.self).bundleURL.deletingLastPathComponent().appendingPathComponent("almena-indexer"))

/// Draws a commit of this project as text: ALMENA_FLOW=<commit> swift test --filter flowOfACommit
@Test(.enabled(if: ProcessInfo.processInfo.environment["ALMENA_FLOW"] != nil)) func flowOfACommit() async throws {
    let commit = ProcessInfo.processInfo.environment["ALMENA_FLOW"]!, git = Git()
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    func facts(_ tree: String) async throws -> [FileFacts] {
        let files = try await git.run(["ls-tree", "-r", "--name-only", tree], in: root).split(separator: "\n").map(String.init).filter(IndexOrder.reads)
        var texts: [String: String] = [:]
        for file in files { texts[file] = try await git.run(["show", "\(tree):\(file)"], in: root) }
        return try await helper.read(files, in: root, texts: texts)
    }
    let before = try await facts(commit + "~1"), after = try await facts(commit)
    let changed = try await git.run(["diff", "--name-only", commit + "~1", commit], in: root).split(separator: "\n").map(String.init)
    let start = Date.now
    let chart = FlowChart(before: before, after: after, changed: changed)
    print("FLOW", chart.flows.count, "flows in", Date.now.timeIntervalSince(start), "others", chart.others)
    for flow in chart.flows.prefix(4) {
        print("FLOW == hidden", flow.hidden, "reach", flow.reach)
        for node in flow.nodes { print("FLOW   ", node.column, node.row, node.role, node.title, node.view ? "[view]" : "", node.entry ? "[entry]" : "", "tests", node.tests) }
        for edge in flow.edges { print("FLOW      ", edge.id, edge.state, edge.possible ? "?" : "") }
    }
}

// MARK: The reader

private func facts(_ texts: [String: String]) async throws -> [FileFacts] {
    try await helper.read(texts.keys.sorted(), in: FileManager.default.temporaryDirectory, texts: texts)
}

private let shop = [
    "CheckoutView.swift": "struct CheckoutView: View {\n    let checkout: Checkout\n    var body: some View { Button(\"Pay\") { Task { await checkout.pay() } } }\n}\n",
    "CartView.swift": "struct CartView: View {\n    @State private var cart = Cart()\n    var body: some View { Text(cart.total().formatted()) }\n}\n",
    "Checkout.swift": "final class Checkout {\n    let api: PaymentAPI\n    var cart: Cart?\n    func pay() async {\n        guard let cart else { return }\n        await api.charge(cart.sum())\n    }\n}\n",
    "Cart.swift": "struct Cart {\n    var coupon = Coupon()\n    func sum() -> Int { 100 }\n    func total() -> Int { coupon.apply(sum()) }\n}\n",
    "Coupon.swift": "struct Coupon { func apply(_ value: Int) -> Int { value - 10 } }\n",
    "PaymentAPI.swift": "protocol PaymentAPI { func charge(_ amount: Int) async }\nstruct Bank: PaymentAPI { func charge(_ amount: Int) async {} }\n",
    "Tests/CheckoutTests.swift": "@Test func pays() async { await Checkout(api: Bank()).pay() }\n"
]

@Test func theFlowGoesFromTheViewToTheProblem() async throws {
    var fixed = shop
    fixed["Checkout.swift"] = shop["Checkout.swift"]!.replacingOccurrences(of: "cart.sum()", with: "cart.total()")
    let chart = FlowChart(before: try await facts(shop), after: try await facts(fixed), changed: ["Checkout.swift", "notes.md"])
    #expect(chart.flows.count == 1 && chart.others == ["notes.md"])
    let flow = try #require(chart.flows.first), pay = try #require(flow.node("Checkout.pay()"))
    #expect(flow.focus == "Checkout.pay()" && pay.role == .changed && pay.tests == 1)
    #expect(flow.news(of: pay.id).gone == ["Cart.sum()"] && flow.news(of: pay.id).new == ["Cart.total()"])
    #expect(flow.reach == ["CheckoutView"])
    #expect(flow.lit(.locate) == ["CheckoutView.body"])
    let view = try #require(flow.node("CheckoutView.body"))
    #expect(view.title == "CheckoutView" && view.view && view.column < pay.column)
    // The protocol is certain, and who keeps it is not.
    #expect(flow.edges.contains { $0.id == "Checkout.pay()→PaymentAPI.charge(_:)" && !$0.possible && $0.state == .same })
    // Every box has its own place.
    let seats = flow.nodes.map { Flow.Seat(column: $0.column, row: $0.row) } + flow.edges.flatMap(\.bends)
    #expect(Set(seats).count == seats.count)
    // The call that is gone jumps over a column, and keeps a place in it.
    #expect(flow.edges.first { $0.id == "Checkout.pay()→Cart.sum()" }?.bends.count == 1)
}

@Test func spacesAndCommentsAreNotAChange() async throws {
    var tidy = shop
    tidy["Cart.swift"] = "struct Cart {\n    var coupon = Coupon()\n\n    // The sum.\n    func sum() -> Int {\n        /* all */ 100\n    }\n    func total() -> Int { coupon.apply( sum() ) }\n}\n"
    #expect(FlowChart(before: try await facts(shop), after: try await facts(tidy), changed: ["Cart.swift"]).flows.isEmpty)
    // Inside a text, a space counts.
    let one = try await facts(["a.swift": "func say() -> String { \"a b\" }"]), two = try await facts(["a.swift": "func say() -> String { \"a  b\" }"])
    #expect(FlowChart(before: one, after: two, changed: ["a.swift"]).flows.count == 1)
}

@Test func whatIsNotCertainIsNotInvented() async throws {
    let code = ["a.swift": """
        struct Row { func help(_ text: String) {}; func toggle(_ x: Int) {}; func highlight(_ x: Int) {} }
        struct Other { func pay() {} }
        struct Shop { func pay() {} }
        func one(_ thing: some Any) {
            Text("a").help("b")
            unknown().toggle()
            unknown().highlight(1)
            unknown().pay()
            let list = [Other()]
            list.first?.pay()
            let pay = 3
            print(pay)
        }
        func again() { again() }
        """]
    let graph = CodeGraph(try await facts(code))
    #expect(graph.callees["one(_:)"] == ["Row.highlight(_:)"])
    #expect(graph.links[CodeGraph.Link(from: "one(_:)", to: "Row.highlight(_:)")] == false)
    #expect(graph.callees["again()"] == nil)
}

@Test func aCircleOfCallsCanBeDrawn() async throws {
    let before = ["a.swift": "func a() { b() }\nfunc b() { c() }\nfunc c() { a() }"], after = ["a.swift": "func a() { b() }\nfunc b() { c(); print(1) }\nfunc c() { a() }"]
    let flow = try #require(FlowChart(before: try await facts(before), after: try await facts(after), changed: ["a.swift"]).flows.first)
    #expect(flow.nodes.count == 3 && !flow.lit(.locate).isEmpty)
    #expect(Flow.Stage.allCases.allSatisfy { flow.lit($0).isSubset(of: Set(flow.nodes.map(\.id))) })
}

@Test func aFunctionThatDisappearsIsStillInTheDrawing() async throws {
    var after = shop
    after["Coupon.swift"] = "struct Coupon {}\n"
    after["Cart.swift"] = shop["Cart.swift"]!.replacingOccurrences(of: "coupon.apply(sum())", with: "sum()")
    let flow = try #require(FlowChart(before: try await facts(shop), after: try await facts(after), changed: ["Coupon.swift", "Cart.swift"]).flows.first)
    #expect(flow.node("Coupon.apply(_:)")?.role == .removed)
    #expect(flow.edges.first { $0.to == "Coupon.apply(_:)" }?.state == .removed)
}

// MARK: Safety

private func project(_ files: [String: String]) throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("almena-flow-\(UUID().uuidString)")
    for (path, text) in files {
        let file = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }
    return folder
}

@Test func theReaderDoesNotLeaveTheProject() async throws {
    let outside = try project(["outside.swift": "func outside() {}"]), folder = try project(["ok.swift": "func ok() {}"])
    defer { [outside, folder].forEach { try? FileManager.default.removeItem(at: $0) } }
    try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("link.swift"), withDestinationURL: outside.appendingPathComponent("outside.swift"))
    #expect(mkfifo(folder.appendingPathComponent("pipe.swift").path, 0o600) == 0)
    try Data(String(repeating: "func big() {}\n", count: 100_000).utf8).write(to: folder.appendingPathComponent("huge.swift"))
    let asked = ["link.swift", "../\(outside.lastPathComponent)/outside.swift", outside.path + "/outside.swift", "pipe.swift", "huge.swift", "ok.swift"]
    let facts = try await helper.read(asked, in: folder)
    #expect(facts.map(\.path) == asked)
    #expect(facts.dropLast().allSatisfy { $0.symbols.isEmpty && $0.partial })
    #expect(facts.last?.symbols.map(\.name) == ["ok()"])
}

/// Code made to break the reader does not take the app with it.
@Test func aVeryDeepFileIsOnlyPartial() async throws {
    let deep = "func deep() { " + String(repeating: "a(", count: 20_000) + "1" + String(repeating: ")", count: 20_000) + " }"
    let answer = try await facts(["deep.swift": deep, "ok.swift": "func ok() {}"])
    #expect(answer.first?.partial == true && answer.last?.symbols.map(\.name) == ["ok()"])
}

/// The program that reads the code cannot reach the network, so drawing the flow cannot use a model.
@Test func theReaderHasNoNetworkAndCannotWriteOrStartPrograms() throws {
    let folder = try project(["in.txt": "in"]), outside = try project(["out.txt": "out"])
    defer { [outside, folder].forEach { try? FileManager.default.removeItem(at: $0) } }
    func attempt(_ program: String, _ arguments: [String]) throws -> Bool {
        let process = Process(), root = try #require(realpath(folder.path, nil))
        defer { free(root) }
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        process.arguments = ["-D", "PROGRAM=\(program)", "-D", "ROOT=\(String(cString: root))", "-p", IndexHelper.sandbox, program] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
    #expect(try attempt("/bin/cat", [folder.path + "/in.txt"]))
    #expect(try !attempt("/bin/cat", [outside.path + "/out.txt"]))
    #expect(try !attempt("/usr/bin/touch", [folder.path + "/new.txt"]))
    #expect(try !attempt("/usr/bin/env", ["/bin/cat", folder.path + "/in.txt"]))
    #expect(try !attempt("/usr/bin/nc", ["-z", "-w", "2", "1.1.1.1", "443"]))
}

/// Nothing of the flow can write to an agent or use the network. If somebody adds it, this fails.
@Test func theFlowNeverTalksToAnAgent() throws {
    let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
    let forbidden = ["reply(", "pasteText", "terminal", ".send(", "interrupt(", "handed", "mention(", "URLSession", "NWConnection", "AgentLaunch", "launch()"]
    var read = 0
    for folder in ["Almena/Features/Flow", "Almena/Services/Index", "CodeFacts", "almena-indexer"] {
        for file in try FileManager.default.contentsOfDirectory(at: sources.appendingPathComponent(folder), includingPropertiesForKeys: nil) where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            read += 1
            for word in forbidden { #expect(!text.contains(word), "\(file.lastPathComponent) uses \(word)") }
        }
    }
    #expect(read >= 7)
}

/// From the files on the disk to the drawing, as in the app.
@MainActor @Test func theFlowFollowsTheTask() async throws {
    let folder = try project(shop), git = Git()
    let session = Session(Program(name: "Codex", executable: URL(fileURLWithPath: "/usr/local/bin/codex")), folder: folder)
    defer { session.history.forget(); try? FileManager.default.removeItem(at: folder) }
    for command in [["init", "-q", "-b", "main"], ["config", "user.email", "demo@example.org"], ["config", "user.name", "Demo"], ["add", "."], ["commit", "-qm", "start"]] {
        try await git.run(command, in: folder)
    }
    await session.history.mark("fix it").value
    await session.examine()
    await session.flow.refresh(session.examiner, session.history.snapshots)
    try #require(session.flow.state == .done)
    #expect(session.flow.chart.flows.isEmpty)
    try Data(shop["Checkout.swift"]!.replacingOccurrences(of: "cart.sum()", with: "cart.total()").utf8).write(to: folder.appendingPathComponent("Checkout.swift"))
    // Even if the agent commits.
    try await git.run(["commit", "-qam", "fix"], in: folder)
    await session.examine()
    await session.flow.refresh(session.examiner, session.history.snapshots)
    #expect(session.flow.chart.flows.map(\.focus) == ["Checkout.pay()"] && !session.flow.partial)
}

/// Without the window, so it also works with the screen locked.
@MainActor private func draw(_ view: NSView, to file: URL) throws {
    // After a scroll, what was already drawn would be used again.
    func renew(_ view: NSView) { view.needsDisplay = true; view.subviews.forEach(renew) }
    renew(view)
    view.layoutSubtreeIfNeeded()
    view.displayIfNeeded()
    let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: image)
    try #require(image.representation(using: .png, properties: [:])).write(to: file)
}

@MainActor private struct Still: WorkspaceInteraction {
    func selectFolder(startingAt folder: URL) -> URL? { nil }
    func selectDocument(startingAt folder: URL) -> URL? { nil }
    func confirm(_ title: String, _ detail: String, action: String) -> Bool { false }
}

/// ALMENA_SNAPSHOTS=folder swift test --filter picturesOfTheFlow. With ALMENA_FLOW_REPO, the last commit of that copy.
private let mvvm = [
    "Checkout/CheckoutView.swift": "struct CheckoutView: View {\n    let model: CheckoutViewModel\n    var body: some View { Button(\"Pay\") { Task { await model.pay() } } }\n}\n",
    "Checkout/CheckoutViewModel.swift": "@Observable final class CheckoutViewModel {\n    let payments: PaymentService\n    var cart: Cart\n    func pay() async {\n        await payments.charge(cart.sum())\n    }\n}\n",
    "Orders/OrdersView.swift": "struct OrdersView: View {\n    let model: OrdersViewModel\n    var body: some View { Text(model.price()) }\n}\n",
    "Orders/OrdersViewModel.swift": "@Observable final class OrdersViewModel {\n    var cart: Cart\n    func price() -> String { cart.total().formatted() }\n}\n",
    "Models/Cart.swift": "struct Cart {\n    var coupon = Coupon()\n    func sum() -> Int { 100 }\n    func total() -> Int { coupon.apply(sum()) }\n}\n",
    "Models/Coupon.swift": "struct Coupon { func apply(_ value: Int) -> Int { value - 10 } }\n",
    "Services/PaymentService.swift": "struct PaymentService { func charge(_ amount: Int) async {} }\n"
]
private let viper = [
    "Pay/PayViewController.swift": "final class PayViewController: UIViewController {\n    let presenter: PayPresenter\n    func tapped() { presenter.pay() }\n}\n",
    "Pay/PayPresenter.swift": "final class PayPresenter {\n    let interactor: PayInteractor\n    let router: PayRouter\n    func pay() {\n        interactor.charge()\n        router.close()\n    }\n}\n",
    "Pay/PayInteractor.swift": "final class PayInteractor {\n    var order: OrderEntity\n    func charge() { send(order.sum()) }\n    func send(_ amount: Int) {}\n}\n",
    "Pay/PayRouter.swift": "final class PayRouter { func close() {} }\n",
    "Pay/OrderEntity.swift": "struct OrderEntity {\n    func sum() -> Int { 100 }\n    func total() -> Int { sum() - 10 }\n}\n"
]

private let server = [
    "src/routes/checkout.routes.ts": "import { CheckoutController } from \"../controllers/checkout.controller\";\n\nconst controller = new CheckoutController();\nrouter.post(\"/checkout\", (req, res) => controller.pay(req, res));\n",
    "src/controllers/checkout.controller.ts": "import { CheckoutService } from \"../services/checkout.service\";\n\nexport class CheckoutController {\n  constructor(private service: CheckoutService) {}\n\n  async pay(req: Request, res: Response) {\n    res.json(await this.service.pay(req.body.id));\n  }\n}\n",
    "src/controllers/orders.controller.ts": "import { Cart } from \"../models/cart\";\n\nexport class OrdersController {\n  price(cart: Cart) {\n    return cart.total();\n  }\n}\n",
    "src/services/checkout.service.ts": "import { CartRepository } from \"../repositories/cart.repository\";\nimport { PaymentGateway } from \"../gateways/payment.gateway\";\n\nexport class CheckoutService {\n  constructor(private carts: CartRepository, private payments: PaymentGateway) {}\n\n  async pay(id: string) {\n    const cart = await this.carts.find(id);\n    return this.payments.charge(cart.sum());\n  }\n}\n",
    "src/repositories/cart.repository.ts": "import { Cart } from \"../models/cart\";\n\nexport class CartRepository {\n  async find(id: string): Promise<Cart> {\n    return db.carts.findOne({ id });\n  }\n}\n",
    "src/gateways/payment.gateway.ts": "export class PaymentGateway {\n  async charge(amount: number) {\n    return fetch(\"/charge\", { method: \"POST\", body: String(amount) });\n  }\n}\n",
    "src/models/cart.ts": "export class Cart {\n  sum(): number {\n    return 100;\n  }\n\n  total(): number {\n    return this.sum() - 10;\n  }\n}\n"
]

/// From the code to the drawing: each box says which part of the project it is.
@Test func theFlowTellsWhichPartItIs() async throws {
    for (story, path, old, new, title, label, touched) in [
        (mvvm, "Checkout/CheckoutViewModel.swift", "cart.sum()", "cart.total()", "CheckoutViewModel.pay()", "VM · MVVM", "VM"),
        (viper, "Pay/PayInteractor.swift", "order.sum()", "order.total()", "PayInteractor.charge()", "I · VIPER", "I"),
        (server, "src/services/checkout.service.ts", "cart.sum()", "cart.total()", "CheckoutService.pay()", "Service", "")
    ] {
        var fixed = story
        fixed[path] = story[path]!.replacingOccurrences(of: old, with: new)
        let before = try await facts(story), after = try await facts(fixed)
        let chart = FlowChart(before: before, after: after, changed: [path, "readme.md"], architecture: Architecture(paths: story.keys, facts: after))
        let flow = try #require(chart.flows.first)
        #expect(flow.node(flow.focus)?.title == title && flow.node(flow.focus)?.place?.label == label)
        #expect(flow.nodes.allSatisfy { $0.place != nil })
        #expect(chart.layers.count == 1 && chart.layers[0].pieces.filter { !$0.files.isEmpty }.map(\.seat.letter) == [touched] && chart.unknown.isEmpty)
    }
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["ALMENA_SNAPSHOTS"] != nil), arguments: ["server", "mvvm", "viper"]) func picturesOfTheFlow(_ kind: String) async throws {
    let environment = ProcessInfo.processInfo.environment, output = URL(fileURLWithPath: environment["ALMENA_SNAPSHOTS"]!), git = Git()
    NSApplication.shared.setActivationPolicy(.accessory)
    let real = environment["ALMENA_FLOW_REPO"].map { URL(fileURLWithPath: $0) }
    if real != nil, kind != "mvvm" { return }
    let (story, edited) = ["mvvm": (mvvm, "Checkout/CheckoutViewModel.swift"), "viper": (viper, "Pay/PayInteractor.swift"), "server": (server, "src/services/checkout.service.ts")][kind]!
    let folder = try real ?? project(story)
    let base = real == nil ? nil : try await git.run(["rev-parse", "HEAD~1"], in: folder).trimmingCharacters(in: .whitespacesAndNewlines)
    let tree = base.map { Worktree(repository: folder, folder: folder, branch: "main", base: $0) }
    let session = Session(Program(name: "Claude Code", executable: URL(fileURLWithPath: "/usr/local/bin/claude")), folder: folder, worktree: tree)
    let previous = Localizer.shared.code
    defer { Localizer.shared.use(previous); session.history.forget(); if real == nil { try? FileManager.default.removeItem(at: folder) } }
    if real == nil {
        for command in [["init", "-q", "-b", "main"], ["config", "user.email", "demo@example.org"], ["config", "user.name", "Demo"], ["add", "."], ["commit", "-qm", "start"]] { try await git.run(command, in: folder) }
        await session.history.mark("fix it").value
        try Data(story[edited]!.replacingOccurrences(of: ".sum()", with: ".total()").utf8).write(to: folder.appendingPathComponent(edited))
        if kind == "mvvm" {
            try Data(story["Models/Cart.swift"]!.replacingOccurrences(of: "coupon.apply(sum())", with: "max(0, coupon.apply(sum()))").utf8).write(to: folder.appendingPathComponent("Models/Cart.swift"))
        }
    }
    let work = Workspace(agents: AgentCatalog(), library: PromptLibrary(), interaction: Still(), defaults: try #require(UserDefaults(suiteName: "almena-\(UUID().uuidString)")))
    for (language, scheme, width) in (kind != "viper" ? [("es", ColorScheme.dark, 1240.0), ("en", .dark, 1240), ("en", .light, 760)] : [("es", .light, 1240)]) as [(String, ColorScheme, Double)] {
        Localizer.shared.use(language)
        if real == nil { session.trail.receive(try JSONSerialization.data(withJSONObject: ["hook_event_name": "PostToolUse", "tool_name": "Edit", "tool_input": ["file_path": folder.path + "/" + edited]]),
                                               said: language == "es" ? "El pago cobra la suma de precios. Debe cobrar el total, que ya aplica el cupón." : "The payment charges the sum. It must charge the total, which applies the coupon.") }
        let palette = Theme.almena.palette(scheme), style = TerminalStyle(palette: palette, typeface: .system, size: 14, metaKey: false)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 720), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: FlowView(session: session, work: work, style: style).frame(width: width, height: 720).tint(palette.tint)
            .environment(\.colorScheme, scheme).environment(\.locale, Localizer.shared.locale))
        window.contentView = host
        window.orderFrontRegardless()
        for _ in 0..<100 where session.flow.state != .done { try await Task.sleep(for: .milliseconds(50)) }
        #expect(session.flow.state == .done && !session.flow.chart.flows.isEmpty)
        try await Task.sleep(for: .milliseconds(1_200))
        let name = (real == nil ? "flow-" + kind : "flow-real") + (width < 1000 ? "-small" : "")
        try draw(host, to: output.appendingPathComponent("\(name)-\(language)-3.png"))
        func scrolls(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrolls) }
        let widest = try #require(scrolls(host).max { ($0.documentView?.frame.width ?? 0) < ($1.documentView?.frame.width ?? 0) })
        // The change is in the middle, or as near as the drawing lets it be.
        let flow = try #require(session.flow.chart.flows.first), node = try #require(flow.node(flow.focus)), scale = session.flow.shown
        let middle = (26 + Double(node.column) * 250 + 98) * scale, seen = widest.contentView.bounds, most = (widest.documentView?.frame.width ?? 0) - seen.width
        #expect(abs(seen.minX - min(max(0, middle - seen.width / 2), most)) < 2)
        for (zoom, mark) in [(nil, "whole"), (1.8, "near")] as [(Double?, String)] {
            if let zoom { session.flow.zoom = zoom } else { session.flow.zoomToFit() }
            try await Task.sleep(for: .milliseconds(400))
            try draw(host, to: output.appendingPathComponent("\(name)-\(language)-\(mark).png"))
        }
        session.flow.zoom = nil
        // The keyboard walks through it.
        window.makeKey()
        for stage in [2, 1, 0] {
            for _ in 0..<1 {
                let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                        characters: "\u{F702}", charactersIgnoringModifiers: "\u{F702}", isARepeat: false, keyCode: 123))
                window.sendEvent(key)
            }
            try await Task.sleep(for: .milliseconds(700))
            try draw(host, to: output.appendingPathComponent("\(name)-\(language)-\(stage).png"))
        }
        // At the first moment, the beginning is on the screen.
        #expect(widest.contentView.bounds.origin.x < 1)
        window.close()
    }
}

/// When a task ends its line is ready, and the project tells what you have not looked at.
@MainActor @Test func theEndOfATaskTellsWhatYouHaveNotSeen() async throws {
    let folder = try project(server), git = Git(), path = "src/services/checkout.service.ts"
    let work = Workspace(agents: AgentCatalog(), library: PromptLibrary(), interaction: Still(), defaults: try #require(UserDefaults(suiteName: "almena-\(UUID().uuidString)")))
    let session = Session(Program(name: "Claude Code", executable: URL(fileURLWithPath: "/usr/local/bin/claude")), folder: folder)
    let knowledge = work.knowledge(of: session)
    defer {
        knowledge.book?.change { $0 = Book.Pages() }
        session.history.forget()
        try? FileManager.default.removeItem(at: folder)
    }
    for command in [["init", "-q", "-b", "main"], ["config", "user.email", "demo@example.org"], ["config", "user.name", "Demo"], ["add", "."], ["commit", "-qm", "start"]] { try await git.run(command, in: folder) }
    await session.history.mark("fix it").value
    try Data(server[path]!.replacingOccurrences(of: ".sum()", with: ".total()").utf8).write(to: folder.appendingPathComponent(path))
    await session.examine()
    // Only when it ends.
    await work.brief(session)
    #expect(session.flow.chart.changes.isEmpty)
    session.receive(AgentEvent(activity: .finished), watched: true)
    await work.brief(session)
    let chart = session.flow.chart, change = try #require(chart.changes.first)
    #expect(chart.changes.count == 1 && change.title == "CheckoutService.pay()" && FlowNote.parts(chart) == [Architecture.Part.service.name])
    #expect(knowledge.waits(change) && chart.flows[0].guessable)

    await session.flow.look(session.history.snapshots)
    let survey = try #require(session.flow.survey)
    #expect(survey.functions.values.filter(knowledge.waits).map(\.title) == ["CheckoutService.pay()"])
    #expect(survey.layers.flatMap(\.pieces).flatMap(\.files).count == server.count && survey.unknown.isEmpty)
    let function = try #require(survey.functions[change.id])
    #expect(await session.flow.code(of: function, session.history.snapshots).map(\.text).contains { $0.contains("cart.total()") })
    knowledge.look(change.id, print: change.after)
    #expect(!knowledge.waits(change) && !survey.functions.values.contains(where: knowledge.waits))
}

/// ALMENA_SNAPSHOTS=folder swift test --filter picturesOfWhatYouHaveNotSeen
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["ALMENA_SNAPSHOTS"] != nil)) func picturesOfWhatYouHaveNotSeen() async throws {
    let output = URL(fileURLWithPath: ProcessInfo.processInfo.environment["ALMENA_SNAPSHOTS"]!), git = Git(), path = "src/services/checkout.service.ts"
    NSApplication.shared.setActivationPolicy(.accessory)
    let folder = try project(server), previous = Localizer.shared.code
    let work = Workspace(agents: AgentCatalog(), library: PromptLibrary(), interaction: Still(), defaults: try #require(UserDefaults(suiteName: "almena-\(UUID().uuidString)")))
    let session = Session(Program(name: "Claude Code", executable: URL(fileURLWithPath: "/usr/local/bin/claude")), folder: folder)
    let knowledge = work.knowledge(of: session), active = Attentive.active
    Attentive.active = { false }
    defer {
        Attentive.active = active
        Localizer.shared.use(previous)
        knowledge.book?.change { $0 = Book.Pages() }
        session.history.forget()
        try? FileManager.default.removeItem(at: folder)
    }
    for command in [["init", "-q", "-b", "main"], ["config", "user.email", "demo@example.org"], ["config", "user.name", "Demo"], ["add", "."], ["commit", "-qm", "start"]] { try await git.run(command, in: folder) }
    await session.history.mark("fix it").value
    try Data(server[path]!.replacingOccurrences(of: ".sum()", with: ".total()").utf8).write(to: folder.appendingPathComponent(path))
    for event in [["hook_event_name": "UserPromptSubmit", "prompt": "El pago cobra de más. Corrígelo."],
                  ["hook_event_name": "PostToolUse", "tool_name": "Edit", "tool_use_id": "1", "tool_input": ["file_path": folder.path + "/" + path]]] as [[String: Any]] {
        session.talk.receive(try JSONSerialization.data(withJSONObject: event))
    }
    session.receive(AgentEvent(activity: .finished), watched: true)
    await session.examine()
    await work.brief(session)
    for (language, scheme) in [("es", ColorScheme.dark), ("en", .light)] {
        Localizer.shared.use(language)
        let palette = Theme.almena.palette(scheme), style = TerminalStyle(palette: palette, typeface: .system, size: 14, metaKey: false)
        func picture(_ name: String, _ view: some View, then: (NSWindow) async throws -> Void = { _ in }) async throws {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 720), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            let host = NSHostingView(rootView: view.frame(width: 1240, height: 720).tint(palette.tint).environment(\.colorScheme, scheme).environment(\.locale, Localizer.shared.locale))
            window.contentView = host
            window.orderFrontRegardless()
            try await Task.sleep(for: .milliseconds(1_800))
            try draw(host, to: output.appendingPathComponent("seen-\(name)-\(language).png"))
            try await then(window)
            window.close()
        }
        try await picture("note", ConsoleView(session: session, work: work, style: style))
        try await picture("project", ProjectMap(session: session, work: work, style: style).background(palette.canvas))
        session.flow.guessing = true
        try await picture("guess", FlowView(session: session, work: work, style: style)) { window in
            window.makeKey()
            window.sendEvent(try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                           characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53)))
            try await Task.sleep(for: .milliseconds(300))
            #expect(!session.flow.guessing)
        }
        session.flow.guessing = false
        let change = try #require(session.flow.chart.changes.first)
        try await picture("flow", FlowView(session: session, work: work, style: style)) { _ in
            // It only counts while Almena is in use.
            #expect(knowledge.waits(change))
            Attentive.active = { true }
            try await Task.sleep(for: .milliseconds(3_200))
            Attentive.active = { false }
            #expect(!knowledge.waits(change))
            knowledge.look(change.id, print: change.before)
        }
    }
}

import AppKit
import SwiftUI
import Testing
@testable import Almena

/// Each colored piece as text, to compare it at a glance.
private func pieces(_ code: String, _ name: String) throws -> [String] {
    let language = try #require(CodeLanguage.of(name))
    return CodeReader.spans(code, language).map { "\($0.token) \((code as NSString).substring(with: $0.range))" }
}

@Test func swiftHasTheColorsOfXcode() throws {
    #expect(try pieces("@MainActor func pay(_ cart: Cart) async { await api.charge(12.5) } // go", "a.swift") ==
        ["attribute @MainActor", "keyword func", "declaration pay", "type Cart", "keyword async", "keyword await", "call charge", "number 12.5", "comment // go"])
    // The code inside a text is code, also with another text in it.
    #expect(try pieces(#"let a = "x \(b.c("y")) z""#, "a.swift") ==
        ["keyword let", "declaration a", "string \"", "string x \\(", "call c", "string \"", "string y\"", "string )", "string  z\""])
    #expect(try pieces("/* a /* b */ c */ let x = #\"no \\(hole) \"here\"#", "a.swift").suffix(3) == ["declaration x", "string #\"", "string no \\(hole) \"here\"#"])
    #expect(try pieces("let t = \"\"\"\n let \"x\"\n \"\"\"\nvar y", "a.swift").suffix(2) == ["keyword var", "declaration y"])
    // A text that somebody forgot to close does not paint the rest of the file.
    #expect(try pieces("let a = \"half\nvar b", "a.swift").suffix(2) == ["keyword var", "declaration b"])
    #expect(try pieces("x.default", "a.swift") == ["call default"])
    #expect(try pieces("$0 + $12.price + 3", "a.swift") == ["call price", "number 3"])
    // The names of the parameters are not words of the language.
    #expect(try pieces("func a(in b: Int, for c: Int) { d(in: 1); for e in f {} }", "a.swift").filter { $0.hasPrefix("keyword") } == ["keyword func", "keyword for", "keyword in"])
    #expect(try pieces("if let a, let b: Int = c {}", "a.swift").filter { $0.hasPrefix("keyword") } == ["keyword if", "keyword let", "keyword let"])
}

@Test func otherLanguagesAreAlsoRead() throws {
    #expect(try pieces("const a = `n ${b(1)} m`", "a.ts") == ["keyword const", "declaration a", "string `", "string n ${", "call b", "number 1", "string }", "string  m`"])
    #expect(try pieces("def go(self): # it's", "a.py") == ["keyword def", "declaration go", "keyword self", "comment # it's"])
    #expect(try pieces("{\"a\": \"b\", \"c\": 1}", "a.json").contains("type a\""))
    #expect(try pieces("echo \"$HOME\" # x", "a.sh").last == "comment # x")
    #expect(CodeLanguage.of("notes.txt") == nil && CodeLanguage.of(".swift") == nil)
    #expect(CodeLanguage.of("swift") != nil && CodeLanguage.of("Dockerfile") != nil)
}

/// Any file, however broken, must give pieces in order and inside the text.
@Test func nothingBreaksTheReader() throws {
    let pool = Array("\"'`#\\({[)}]/*\n$@ab1.é🙂 ").map(String.init)
    var seed: UInt64 = 7
    func next(_ most: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) % most }
    for name in ["a.swift", "a.ts", "a.py", "a.c", "a.rs", "a.sh", "a.json", "a.yml", "a.html", "a.css"] {
        let language = try #require(CodeLanguage.of(name))
        for _ in 0..<300 {
            let text = (0..<40).map { _ in pool[next(pool.count)] }.joined(), length = (text as NSString).length
            var last = 0
            for span in CodeReader.spans(text, language) {
                #expect(span.range.location >= last && NSMaxRange(span.range) <= length && span.range.length > 0)
                last = NSMaxRange(span.range)
            }
            #expect(String(Theme.almena.palette(.dark).painted(text, CodeReader.spans(text, language)).characters) == text)
        }
    }
}

@Test func aChangeKeepsWhatWasApartFromWhatIs() throws {
    let rows = [CodeRow(number: nil, kind: .gap, text: "@@"), CodeRow(number: 1, kind: .same, text: "still a comment"), CodeRow(number: 2, kind: .same, text: "*/ let a"),
                CodeRow(number: 3, kind: .removed, text: "/* open"), CodeRow(number: 3, kind: .added, text: "let b"), CodeRow(number: 4, kind: .added, text: "let c")]
    let spans = CodeRow.spans(rows, CodeLanguage.of("a.swift"))
    #expect(spans.map { $0.first?.token } == [nil, .comment, .comment, .comment, .keyword, .keyword])
}

@Test func everyColorOfTheCodeCanBeRead() {
    func light(_ rgb: [Double]) -> Double {
        let parts = rgb.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }
    func parts(_ value: Int) -> [Double] { [16, 8, 0].map { Double(value >> $0 & 255) / 255 } }
    for theme in Theme.allCases {
        for scheme in [ColorScheme.light, .dark] {
            let palette = theme.palette(scheme), paper = parts(palette.paper)
            let papers = [paper, zip(paper, parts(palette.ansi[2])).map { $0 + ($1 - $0) * (palette.dark ? 0.13 : 0.1) }, zip(paper, parts(palette.ansi[1])).map { $0 + ($1 - $0) * (palette.dark ? 0.15 : 0.09) }]
            for token in CodeToken.allCases {
                for paper in papers {
                    let one = light(parts(palette.code(token))), two = light(paper), contrast = (max(one, two) + 0.05) / (min(one, two) + 0.05)
                    #expect(contrast >= 4.5, "\(theme) \(scheme) \(token) \(contrast)")
                }
            }
        }
    }
}

@Test func theFlowShowsTheWholeFunctionWithItsChange() throws {
    let text = "func a() {}\nfunc pay() {\n    one()\n    three()\n}\nfunc z() {}\n"
    let change = FileChange.parse("diff --git a/a.swift b/a.swift\n--- a/a.swift\n+++ b/a.swift\n@@ -1,6 +1,6 @@\n func a() {}\n func pay() {\n     one()\n-    two()\n+    three()\n }\n func z() {}\n")
    var node = Flow.Node(id: "pay()", title: "pay()", path: "a.swift", line: 2, end: 5, role: .changed)
    #expect(FlowReader.rows(text, node, change.first).map { "\($0.kind) \($0.text)" } == ["same func pay() {", "same     one()", "removed     two()", "added     three()", "same }"])
    node.role = .near
    #expect(FlowReader.rows(text, node, nil).allSatisfy { $0.kind == .same })
    node.line = 40; node.end = 50
    #expect(FlowReader.rows(text, node, nil).isEmpty)
}

@MainActor @Test func theZoomStaysWithinReason() {
    let reader = FlowReader(folder: URL(fileURLWithPath: "/tmp"))
    for _ in 0..<40 { reader.zoom(by: 1.2) }
    #expect(reader.zoom == 3)
    for _ in 0..<40 { reader.zoom(by: 0.8) }
    #expect(reader.zoom == 0.25)
    // A very big drawing can always be seen whole.
    reader.whole = 0.1
    reader.zoomToFit()
    #expect(reader.zoom == 0.1)
    #expect(PanelDivider.fit(900, 200...400) == 400 && PanelDivider.limits(300, 100) == 300...300)
}

@MainActor private func editor(_ text: String, _ path: String, _ scheme: ColorScheme, _ size: CGSize) -> (NSWindow, CodeScroll) {
    let scroll = CodeScroll()
    scroll.frame = CGRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: scroll.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
    let palette = Theme.almena.palette(scheme)
    window.backgroundColor = NSColor(rgb: palette.paper)
    window.contentView = scroll
    scroll.style = TerminalStyle(palette: palette, typeface: .system, size: 14, metaKey: false)
    scroll.path = path
    scroll.backgroundColor = NSColor(rgb: palette.paper)
    scroll.writer.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
    scroll.writer.textColor = NSColor(rgb: palette.ink)
    scroll.writer.string = text
    scroll.read()
    scroll.layoutSubtreeIfNeeded()
    return (window, scroll)
}

/// The colors are only paint: they are neither in the text nor in what is undone.
@MainActor @Test func theEditorPaintsWithoutTouchingTheText() throws {
    let long = (1...30_000).map { "let value\($0) = \"text\" // note\n" }.joined()
    let (window, scroll) = editor(long, "a.swift", .dark, CGSize(width: 700, height: 500))
    defer { window.close() }
    #expect(scroll.writer.string == long && scroll.starts.count == 30_001 && !scroll.writer.undoManager!.canUndo)
    let layout = try #require(scroll.writer.layoutManager)
    func color(_ place: Int) -> NSColor? { layout.temporaryAttribute(.foregroundColor, atCharacterIndex: place, effectiveRange: nil) as? NSColor }
    #expect(color(0) == NSColor(rgb: Theme.almena.palette(.dark).code(.keyword)))
    #expect(color((long as NSString).length - 5) == nil)
    let began = Date.now
    scroll.read()
    print("EDITOR 30000 lines read in", Date.now.timeIntervalSince(began))
}

/// ALMENA_SNAPSHOTS=folder swift test --filter picturesOfTheCode
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["ALMENA_SNAPSHOTS"] != nil)) func picturesOfTheCode() throws {
    let output = URL(fileURLWithPath: ProcessInfo.processInfo.environment["ALMENA_SNAPSHOTS"]!)
    let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources/Almena/Services/Index/IndexHelper.swift")
    for scheme in [ColorScheme.dark, .light] {
        let (window, scroll) = editor(try String(contentsOf: source, encoding: .utf8), source.path, scheme, CGSize(width: 1100, height: 760))
        let image = try #require(scroll.bitmapImageRepForCachingDisplay(in: scroll.bounds))
        scroll.cacheDisplay(in: scroll.bounds, to: image)
        try #require(image.representation(using: .png, properties: [:])).write(to: output.appendingPathComponent("editor-\(scheme == .dark ? "dark" : "light").png"))
        window.close()
    }
}

private struct Panels: View {
    @AppStorage("panel") private var width = 200.0
    var body: some View {
        HStack(spacing: 0) {
            Color.red.frame(width: width)
            PanelDivider(size: $width, usual: 200, limits: 100...300)
            Color.blue
        }.frame(width: 600, height: 200)
    }
}

/// The real mouse: a drag changes the size, it is kept, and it does not go past its limits.
@MainActor @Test func aPanelChangesItsSizeWithTheMouse() async throws {
    let defaults = try #require(UserDefaults(suiteName: "almena-\(UUID().uuidString)"))
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 600, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: Panels().defaultAppStorage(defaults))
    window.orderFrontRegardless()
    defer { window.close() }
    try await Task.sleep(for: .milliseconds(200))
    func mouse(_ type: NSEvent.EventType, _ x: Double) throws {
        window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: 100), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                         windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
    }
    func drag(_ from: Double, _ to: Double) async throws {
        try mouse(.leftMouseDown, from)
        for step in 1...5 { try mouse(.leftMouseDragged, from + (to - from) * Double(step) / 5); try await Task.sleep(for: .milliseconds(20)) }
        try mouse(.leftMouseUp, to)
        try await Task.sleep(for: .milliseconds(100))
    }
    try await drag(201, 251)
    #expect(abs(defaults.double(forKey: "panel") - 250) < 2)
    try await drag(defaults.double(forKey: "panel") + 1, 590)
    #expect(defaults.double(forKey: "panel") == 300)
}

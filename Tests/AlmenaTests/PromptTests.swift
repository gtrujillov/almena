import AppKit
import SwiftUI
import Testing
@testable import Almena

@MainActor private struct Quiet: WorkspaceInteraction {
    func selectFolder(startingAt folder: URL) -> URL? { nil }
    func selectDocument(startingAt folder: URL) -> URL? { nil }
    func confirm(_ title: String, _ detail: String, action: String) -> Bool { false }
}

@MainActor private func writer(in view: NSView?) -> Writer? {
    guard let view else { return nil }
    return view as? Writer ?? view.subviews.lazy.compactMap { writer(in: $0) }.first
}

@MainActor private func press(_ code: UInt16, _ text: String = "", _ flags: NSEvent.ModifierFlags = [], in writer: Writer) throws {
    writer.keyDown(with: try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                                       characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)))
}

/// The real field, inside the readable view.
@MainActor @Test func whatYouWriteIsAlwaysInSight() async throws {
    let defaults = try #require(UserDefaults(suiteName: "almena-\(UUID().uuidString)"))
    let work = Workspace(agents: AgentCatalog(), library: PromptLibrary(), interaction: Quiet(), defaults: defaults)
    let session = Session(Program(name: "Claude Code", executable: URL(fileURLWithPath: "/usr/local/bin/claude")), folder: FileManager.default.temporaryDirectory)
    let style = TerminalStyle(palette: Theme.almena.palette(.light), typeface: .system, size: 14, metaKey: false)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: ConsoleView(session: session, work: work, style: style).frame(width: 700, height: 500))
    window.orderBack(nil)
    defer { window.close() }
    func settle() async throws { try await Task.sleep(for: .milliseconds(150)) }
    try await settle()
    let field = try #require(writer(in: window.contentView))
    func shown() -> CGFloat { field.enclosingScrollView?.frame.height ?? 0 }
    /// All the lines are on screen, none is cut.
    func whole() -> Bool { field.visibleRect.height >= field.frame.height - 1 }
    let line = shown()
    #expect(line > 10 && line < 30)

    field.insertText("one two", replacementRange: field.selectedRange())
    try await settle()
    #expect(shown() == line && whole())
    // The new line goes where the cursor is, not to the end.
    field.setSelectedRange(NSRange(location: 3, length: 0))
    try press(36, "\r", .shift, in: field)
    try await settle()
    #expect(field.string == "one\n two" && field.selectedRange().location == 4)
    #expect(abs(shown() - line * 2) < 2 && whole())
    // A line that is still empty also has its place.
    field.setSelectedRange(NSRange(location: 8, length: 0))
    try press(36, "\r", .option, in: field)
    try await settle()
    #expect(abs(shown() - line * 3) < 2 && whole())
    // Long sentences wrap.
    field.insertText(String(repeating: "a rather long message ", count: 12), replacementRange: field.selectedRange())
    try await settle()
    #expect(shown() > line * 5 && whole())
    // From twenty lines on it scrolls, and the cursor stays in sight.
    field.insertText(String(repeating: "line\n", count: 40), replacementRange: field.selectedRange())
    try await settle()
    #expect(abs(shown() - line * 20) < 3 && !whole())
    #expect(field.visibleRect.maxY >= field.frame.maxY - line)
    // ⌃C clears it and it is one line again.
    try press(8, "c", .control, in: field)
    try await settle()
    #expect(field.string.isEmpty && shown() == line)
}

@MainActor @Test func theFieldSendsOnlyWithReturn() throws {
    let scroll = WritingScroll()
    var sent = 0, keys = 0
    scroll.writer.submit = { sent += 1 }
    scroll.writer.press = { _ in keys += 1; return false }
    try press(36, "\r", in: scroll.writer)
    #expect(sent == 1)
    try press(36, "\r", .shift, in: scroll.writer)
    #expect(sent == 1 && scroll.writer.string == "\n")
    // Return accepts the word that is being composed; it does not send it.
    scroll.writer.setMarkedText("かん", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
    try press(36, "\r", in: scroll.writer)
    #expect(sent == 1)
}

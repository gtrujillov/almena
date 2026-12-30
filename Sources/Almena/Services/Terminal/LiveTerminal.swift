import AppKit
import SwiftTerm

@MainActor
final class LiveTerminal: LocalProcessTerminalView {
    private let policy = TerminalPolicy()
    var attached: (() -> Void)?
    var focused: (() -> Void)?
    var typed: ((ArraySlice<UInt8>) -> Void)?

    /// The last lines, wherever the user has scrolled to.
    var screen: [String] {
        String(decoding: getBufferAsData(), as: UTF8.self).replacingOccurrences(of: "\0", with: " ")
            .split(separator: "\n", omittingEmptySubsequences: false).suffix(80).map(String.init)
    }

    func configure() {
        terminalDelegate = policy
        enableRectangularAreaChecksum = false
    }

    func runShell(in folder: URL) {
        var environment = Terminal.getEnvironmentVariables(termName: "xterm-256color")
        environment += ["TERM_PROGRAM=Almena", "SHELL=\(ShellEnvironment.shell)"]
        startProcess(executable: ShellEnvironment.shell, args: ["-il"], environment: environment, currentDirectory: folder.path)
    }

    func run(_ target: URL, arguments: [String], environment: [String], in folder: URL) {
        startProcess(executable: target.path, args: arguments, environment: environment, currentDirectory: folder.path)
    }

    override func mouseDown(with event: NSEvent) {
        focused?()
        super.mouseDown(with: event)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { attached?() }
    }
}

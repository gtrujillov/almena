//
//  TerminalPolicy.swift
//  Almena
//
//  Created by Gonzalo Trujillo Vallejo on 29/12/2026.
//

import AppKit
import SwiftTerm

// SwiftTerm routes terminal escape sequences through this delegate. Ordinary
// user-initiated copy and paste stay in TerminalView's standard responder chain.
@MainActor
final class TerminalPolicy: TerminalViewDelegate {
    func clipboardCopy(source: TerminalView, content: Data) {}
    func clipboardRead(source: TerminalView) -> Data? { nil }
    func setTerminalTitle(source: TerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func scrolled(source: TerminalView, position: Double) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}

    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        (source as? LiveTerminal)?.sizeChanged(source: source, newCols: newCols, newRows: newRows)
    }

    func send(source: TerminalView, data: ArraySlice<UInt8>) {
        guard let terminal = source as? LiveTerminal else { return }
        terminal.typed?(data)
        terminal.send(source: source, data: data)
    }

    func bell(source: TerminalView, style: BellStyle) {
        (source as? LiveTerminal)?.bell(source: source, style: style)
    }

    func notification(source: TerminalView, title: String, body: String) {
        (source as? LiveTerminal)?.notification(source: source, title: title, body: body)
    }

    static func webLink(_ input: String) -> URL? {
        guard let link = URL(string: input, encodingInvalidCharacters: false),
              let scheme = link.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let host = link.host, !host.isEmpty, link.user == nil, link.password == nil else { return nil }
        return link
    }

    func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {
        if request.isExplicit { Self.ask(toOpen: request.link) } else if let link = Self.webLink(request.link) { NSWorkspace.shared.open(link) }
    }

    /// The visible text of a link may say something else, so its address is shown first.
    static func ask(toOpen text: String) {
        guard let link = webLink(text) else { return }
        let alert = NSAlert()
        alert.messageText = L("Open this link in your browser?")
        alert.informativeText = link.absoluteString
        alert.addButton(withTitle: L("Cancel"))
        alert.addButton(withTitle: L("Open"))
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        NSWorkspace.shared.open(link)
    }
}

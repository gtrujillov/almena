import SwiftUI
import SwiftTerm

struct TerminalPane: NSViewRepresentable {
    let session: Session
    let visible: Bool
    let selected: Bool
    let style: TerminalStyle

    class Coordinator {
        var focused = false
        var style: TerminalStyle?
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> LocalProcessTerminalView {
        session.terminal.attached = { [weak session] in
            DispatchQueue.main.async { session?.focus() }
        }
        return session.terminal
    }

    func updateNSView(_ view: LocalProcessTerminalView, context: Context) {
        let state = context.coordinator
        if state.style?.palette != style.palette {
            let palette = style.palette
            let accent = NSColor(rgb: palette.accent)
            view.nativeBackgroundColor = NSColor(rgb: palette.paper)
            view.nativeForegroundColor = NSColor(rgb: palette.ink)
            view.caretColor = accent
            view.selectedTextBackgroundColor = accent.withAlphaComponent(0.25)
            view.installColors(palette.ansi.map {
                SwiftTerm.Color(red8: UInt16($0 >> 16 & 255), green8: UInt16($0 >> 8 & 255), blue8: UInt16($0 & 255))
            })
            view.needsDisplay = true
        }
        if state.style?.size != style.size || state.style?.typeface != style.typeface {
            view.font = style.typeface.font(style.size)
        }
        if state.style?.metaKey != style.metaKey { view.optionAsMetaKey = style.metaKey }
        state.style = style
        if visible && !session.started { DispatchQueue.main.async { [weak session] in session?.launch() } }
        if selected && !state.focused { DispatchQueue.main.async { [weak session] in session?.focus() } }
        state.focused = selected
    }
}

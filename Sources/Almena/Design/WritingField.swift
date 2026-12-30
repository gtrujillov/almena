import AppKit
import SwiftUI

/// Where messages are written. It grows with every line, so nothing that you write is out of sight,
/// and from `maxLines` on it scrolls. Return sends; with ⇧ or ⌥ it starts a new line where the cursor is.
struct WritingField: NSViewRepresentable {
    enum Key { case interrupt, escape, up, down, letter(String) }

    @Binding var text: String
    let label: String
    let font: NSFont
    let ink: NSColor
    let accent: NSColor
    /// Each new value brings the keyboard here.
    var focus = 0
    var maxLines = 20
    var submit: () -> Void
    /// Says whether it has used the key. If not, the key does what it always does.
    var press: (Key) -> Bool = { _ in false }

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var field: WritingField
        var focused = 0
        init(_ field: WritingField) { self.field = field }
        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            field.text = view.string
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WritingScroll {
        let scroll = WritingScroll()
        let view = scroll.writer
        view.delegate = context.coordinator
        view.press = { [coordinator = context.coordinator] in coordinator.field.press($0) }
        view.submit = { [coordinator = context.coordinator] in coordinator.field.submit() }
        return scroll
    }

    func updateNSView(_ scroll: WritingScroll, context: Context) {
        let view = scroll.writer
        context.coordinator.field = self
        if view.font != font { view.font = font }
        view.textColor = ink
        view.insertionPointColor = accent
        view.selectedTextAttributes = [.backgroundColor: accent.withAlphaComponent(0.25)]
        view.setAccessibilityLabel(label)
        // While an accent or a Japanese word is being composed, the text belongs to the keyboard.
        if view.string != text, !view.hasMarkedText() {
            view.string = text
            view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        }
        if context.coordinator.focused != focus {
            context.coordinator.focused = focus
            scroll.takeFocus()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: WritingScroll, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return CGSize(width: width, height: Self.height(of: nsView.writer.string, font: font, width: width, maxLines: maxLines))
    }

    static func height(of text: String, font: NSFont, width: CGFloat, maxLines: Int) -> CGFloat {
        let storage = NSTextStorage(string: text, attributes: [.font: font])
        let layout = NSLayoutManager(), container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        let line = layout.defaultLineHeight(for: font)
        return ceil(min(max(line, layout.usedRect(for: container).height), line * CGFloat(maxLines)))
    }
}

final class WritingScroll: NSScrollView {
    let writer: Writer
    private var wanted = false

    init() {
        // Measured with the same system that draws it.
        let storage = NSTextStorage(), layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        writer = Writer(frame: .zero, textContainer: container)
        writer.storage = storage
        super.init(frame: .zero)
        writer.textContainerInset = .zero
        writer.drawsBackground = false
        writer.isRichText = false
        writer.importsGraphics = false
        writer.allowsUndo = true
        writer.isVerticallyResizable = true
        writer.isHorizontallyResizable = false
        writer.autoresizingMask = .width
        writer.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        // Commands and code must arrive as they were typed.
        writer.isAutomaticQuoteSubstitutionEnabled = false
        writer.isAutomaticDashSubstitutionEnabled = false
        writer.isAutomaticTextReplacementEnabled = false
        writer.isAutomaticSpellingCorrectionEnabled = false
        writer.isContinuousSpellCheckingEnabled = false
        documentView = writer
        drawsBackground = false
        hasVerticalScroller = true
        autohidesScrollers = true
        scrollerStyle = .overlay
        verticalScrollElasticity = .none
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    /// Always over the text, also with a mouse. A bar with its own room makes the text narrower than what was measured,
    /// so its last line would be cut.
    override var scrollerStyle: NSScroller.Style {
        get { .overlay }
        set { super.scrollerStyle = .overlay }
    }

    func takeFocus() {
        wanted = window == nil
        window?.makeFirstResponder(writer)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if wanted, window != nil { takeFocus() }
    }

    /// If everything fits, the wheel moves the conversation.
    override func scrollWheel(with event: NSEvent) {
        if writer.frame.height > contentView.bounds.height + 1 { super.scrollWheel(with: event) } else { nextResponder?.scrollWheel(with: event) }
    }
}

final class Writer: NSTextView {
    /// The text view does not keep it alive.
    var storage: NSTextStorage?
    var press: (WritingField.Key) -> Bool = { _ in false }
    var submit: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if hasMarkedText() { super.keyDown(with: event); return }
        switch event.keyCode {
        case 36, 76:
            if flags.contains(.shift) || flags.contains(.option) { insertText("\n", replacementRange: selectedRange()) } else { submit() }
        case 53: _ = press(.escape)
        case 126 where flags.isEmpty: if !press(.up) { super.keyDown(with: event) }
        case 125 where flags.isEmpty: if !press(.down) { super.keyDown(with: event) }
        default:
            if flags == .control, event.charactersIgnoringModifiers == "c" { if press(.interrupt) { return } }
            if flags.isEmpty, let letter = event.characters, letter.count == 1, press(.letter(letter)) { return }
            super.keyDown(with: event)
        }
    }
}

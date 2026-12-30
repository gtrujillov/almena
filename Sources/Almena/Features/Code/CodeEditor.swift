import AppKit
import SwiftUI

/// A file to read or correct, with the colors and the line numbers of Xcode.
struct CodeEditor: NSViewRepresentable {
    @Binding var text: String
    let path: String
    let label: String
    let style: TerminalStyle

    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var editor: CodeEditor
        init(_ editor: CodeEditor) { self.editor = editor }
        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            editor.text = view.string
            (view.enclosingScrollView as? CodeScroll)?.read()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> CodeScroll {
        let scroll = CodeScroll()
        scroll.writer.delegate = context.coordinator
        return scroll
    }

    func updateNSView(_ scroll: CodeScroll, context: Context) {
        context.coordinator.editor = self
        let view = scroll.writer, new = view.string != text && !view.hasMarkedText()
        if new { view.string = text; view.setSelectedRange(NSRange(location: 0, length: 0)) }
        view.setAccessibilityLabel(label)
        guard new || scroll.style != style || scroll.path != path else { return }
        scroll.path = path
        scroll.style = style
        scroll.backgroundColor = NSColor(rgb: style.palette.paper)
        view.font = style.typeface.font(style.size)
        view.textColor = NSColor(rgb: style.palette.ink)
        view.insertionPointColor = NSColor(rgb: style.palette.accent)
        view.selectedTextAttributes = [.backgroundColor: NSColor(rgb: style.palette.accent).withAlphaComponent(0.25)]
        scroll.read()
    }
}

final class CodeScroll: NSScrollView {
    let writer: NSTextView
    private let storage = NSTextStorage(), manager = NSLayoutManager()
    var style: TerminalStyle?
    var path = ""
    private(set) var spans: [CodeSpan] = []
    /// Where each line begins.
    private(set) var starts = [0]

    init() {
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 6
        manager.allowsNonContiguousLayout = true
        storage.addLayoutManager(manager)
        manager.addTextContainer(container)
        writer = NSTextView(frame: .zero, textContainer: container)
        super.init(frame: .zero)
        writer.textContainerInset = CGSize(width: 4, height: 12)
        writer.drawsBackground = false
        writer.isRichText = false
        writer.importsGraphics = false
        writer.allowsUndo = true
        writer.isVerticallyResizable = true
        writer.isHorizontallyResizable = false
        writer.autoresizingMask = .width
        writer.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        // Code must stay as it was typed.
        writer.isAutomaticQuoteSubstitutionEnabled = false
        writer.isAutomaticDashSubstitutionEnabled = false
        writer.isAutomaticTextReplacementEnabled = false
        writer.isAutomaticSpellingCorrectionEnabled = false
        writer.isContinuousSpellCheckingEnabled = false
        writer.isGrammarCheckingEnabled = false
        documentView = writer
        drawsBackground = true
        hasVerticalScroller = true
        autohidesScrollers = true
        verticalRulerView = CodeRuler(self)
        hasVerticalRuler = true
        rulersVisible = true
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSView.boundsDidChangeNotification, object: contentView)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(writer)
    }

    override func layout() {
        super.layout()
        paint()
    }

    @objc private func moved() { paint(); verticalRulerView?.needsDisplay = true }

    func read() {
        let text = writer.string
        spans = CodeLanguage.of(path).map { CodeReader.spans(text, $0) } ?? []
        starts = [0]
        for (index, unit) in text.utf16.enumerated() where unit == 10 { starts.append(index + 1) }
        (verticalRulerView as? CodeRuler)?.resize()
        verticalRulerView?.needsDisplay = true
        paint()
    }

    var visible: NSRange {
        guard let container = writer.textContainer else { return NSRange() }
        let glyphs = manager.glyphRange(forBoundingRect: contentView.bounds.insetBy(dx: 0, dy: -200), in: container)
        return manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    }

    /// Only what can be seen, so a long file is as quick as a short one. The colors are not part of the text nor of what is undone.
    private func paint() {
        guard let palette = style?.palette else { return }
        let range = visible
        manager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
        var low = 0, high = spans.count
        while low < high { let middle = (low + high) / 2; if NSMaxRange(spans[middle].range) <= range.location { low = middle + 1 } else { high = middle } }
        while low < spans.count, spans[low].range.location < NSMaxRange(range) {
            if NSMaxRange(spans[low].range) <= storage.length { manager.addTemporaryAttribute(.foregroundColor, value: NSColor(rgb: palette.code(spans[low].token)), forCharacterRange: spans[low].range) }
            low += 1
        }
    }
}

private final class CodeRuler: NSRulerView {
    private weak var code: CodeScroll?

    init(_ scroll: CodeScroll) {
        code = scroll
        super.init(scrollView: scroll, orientation: .verticalRuler)
        clientView = scroll.writer
        clipsToBounds = true
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }

    private var ink: [NSAttributedString.Key: Any] {
        let style = code?.style
        return [.font: style.map { $0.typeface.font(max(9, $0.size - 2)) } ?? .monospacedSystemFont(ofSize: 11, weight: .regular), .foregroundColor: NSColor.secondaryLabelColor]
    }

    func resize() {
        let digits = max(3, String(code?.starts.count ?? 1).count)
        ruleThickness = ceil(CGFloat(digits) * ("0" as NSString).size(withAttributes: ink).width) + 20
    }

    override func draw(_ rect: NSRect) { drawHashMarksAndLabels(in: rect) }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let code, let layout = code.writer.layoutManager else { return }
        let range = code.visible, inset = code.writer.textContainerInset.height, length = (code.writer.string as NSString).length
        var low = 0, high = code.starts.count
        while low < high { let middle = (low + high) / 2; if code.starts[middle] < range.location { low = middle + 1 } else { high = middle } }
        for index in low..<code.starts.count {
            let start = code.starts[index]
            guard start <= NSMaxRange(range) else { break }
            let line = start < length ? layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: start), effectiveRange: nil) : layout.extraLineFragmentRect
            guard line.height > 0 else { continue }
            let number = String(index + 1) as NSString, size = number.size(withAttributes: ink)
            let y = convert(CGPoint(x: 0, y: line.minY + inset), from: code.writer).y
            number.draw(at: CGPoint(x: ruleThickness - size.width - 8, y: y + (line.height - size.height) / 2), withAttributes: ink)
        }
    }
}

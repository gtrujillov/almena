import AppKit
import SwiftUI

extension Palette {
    /// The colors of Xcode, a little clearer where they would be hard to read on this paper.
    func code(_ token: CodeToken) -> Int {
        switch token {
        case .keyword: return dark ? 0xff7ab2 : 0x9b2393
        case .string: return dark ? 0xff8170 : 0xb81712
        case .number: return dark ? 0xd9c97c : 0x1c00cf
        case .comment: return dark ? 0x929fad : 0x566370
        case .type: return dark ? 0xd4b1ff : 0x3900a0
        case .call: return dark ? 0x7fd0bb : 0x23595f
        case .declaration: return dark ? 0x6bdfff : 0x0b4f79
        case .attribute: return dark ? 0xffa14f : 0x643820
        }
    }

    func painted(_ text: String, _ spans: [CodeSpan], skipping margin: Int = 0) -> AttributedString {
        let whole = text as NSString
        var result = AttributedString(), last = min(margin, whole.length)
        func add(_ range: NSRange, _ token: CodeToken?) {
            guard range.length > 0 else { return }
            var piece = AttributedString(whole.substring(with: range))
            piece.foregroundColor = Color(nsColor: NSColor(rgb: token.map(code) ?? ink))
            if token == .keyword { piece.inlinePresentationIntent = .stronglyEmphasized }
            result += piece
        }
        for span in spans where NSMaxRange(span.range) > last && NSMaxRange(span.range) <= whole.length {
            let from = max(last, span.range.location)
            add(NSRange(location: last, length: from - last), nil)
            add(NSRange(location: from, length: NSMaxRange(span.range) - from), span.token)
            last = NSMaxRange(span.range)
        }
        add(NSRange(location: last, length: whole.length - last), nil)
        // An empty row must be as high as the others.
        return result.characters.isEmpty ? AttributedString(" ") : result
    }

    /// The change is told by the paper, so the ink is free to tell what the code is.
    func paper(_ kind: CodeRow.Kind) -> Color {
        switch kind {
        case .added: return added.opacity(dark ? 0.13 : 0.1)
        case .removed: return removed.opacity(dark ? 0.15 : 0.09)
        case .gap: return .primary.opacity(0.04)
        case .same: return .clear
        }
    }
}

extension TerminalStyle {
    /// The type that you chose in Settings, a point smaller.
    var codeFont: Font { Font(typeface.font(max(10, size - 1))) }
    func codeWidth(_ letters: Int) -> CGFloat { CGFloat(letters) * ("0" as NSString).size(withAttributes: [.font: typeface.font(max(10, size - 1))]).width }
}

/// A line of code. If it does not fit, what goes on below keeps its place, so the shape of the code can still be seen.
struct CodeText: View {
    let text: String
    let spans: [CodeSpan]
    var margin = 0
    let style: TerminalStyle

    var body: some View {
        let front = text.prefix { $0 == " " || $0 == "\t" }
        let depth = front.dropFirst(margin).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        Text(style.palette.painted(text, spans, skipping: front.utf16.count))
            .padding(.leading, style.codeWidth(depth)).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Code to read: its colors, the number of each line and what has changed.
struct CodeRows: View, Equatable {
    let rows: [CodeRow]
    let path: String
    let style: TerminalStyle

    var body: some View {
        let palette = style.palette, spans = CodeRow.spans(rows, CodeLanguage.of(path))
        // The space that all of them have in front says nothing here.
        let margin = rows.filter { $0.kind != .gap && !$0.text.allSatisfy(\.isWhitespace) }.map { $0.text.prefix(while: \.isWhitespace).utf16.count }.min() ?? 0
        let digits = String(rows.compactMap(\.number).max() ?? 0).count
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows.indices, id: \.self) { index in
                let row = rows[index]
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(verbatim: row.number.map(String.init) ?? "").foregroundStyle(.secondary).frame(width: style.codeWidth(digits + 1), alignment: .trailing).textSelection(.disabled)
                    Text(verbatim: row.kind == .added ? "+" : row.kind == .removed ? "−" : "")
                        .foregroundStyle(row.kind == .added ? palette.added : palette.removed).frame(width: style.codeWidth(3)).textSelection(.disabled)
                    CodeText(text: row.text, spans: spans[index], margin: margin, style: style)
                }
                .padding(.vertical, 1.5).padding(.trailing, 8).background { Rectangle().fill(palette.paper(row.kind)) }
                .accessibilityElement(children: .combine)
            }
        }.font(style.codeFont).textSelection(.enabled)
    }
}

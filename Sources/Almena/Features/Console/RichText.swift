import SwiftUI

/// The part of Markdown that agents use. Anything else stays readable as it was written.
struct RichText: View {
    enum Block: Equatable {
        case paragraph(String), heading(String), item(mark: String, depth: Int, String), code(String, String = ""), quote(String), rule
    }
    let text: String
    let style: TerminalStyle

    static func blocks(_ text: String) -> [Block] {
        var result: [Block] = [], paragraph: [String] = [], code: [String]?, language = "", table = false
        func close() {
            if !paragraph.isEmpty { result.append(.paragraph(paragraph.joined(separator: "\n"))) }
            paragraph = []
        }
        for row in text.components(separatedBy: "\n") {
            let line = row.trimmingCharacters(in: .whitespaces)
            let inTable = table
            table = code == nil && line.hasPrefix("|")
            if line.hasPrefix("```") {
                if let lines = code { result.append(.code(lines.joined(separator: "\n"), language)); code = nil } else { close(); code = []; language = String(line.dropFirst(3).prefix { !$0.isWhitespace && $0 != "{" && $0 != ":" }) }
                continue
            }
            if code != nil { code?.append(row); continue }
            if line.isEmpty { close(); continue }
            let depth = min(4, row.prefix { $0 == " " || $0 == "\t" }.count / 2)
            if line.hasPrefix("|") {
                close()
                if inTable, case .code(let rows, _) = result.last { result[result.count - 1] = .code(rows + "\n" + line) } else { result.append(.code(line)) }
            } else if let heading = line.firstMatch(of: #/^#{1,6} (.+)/#) { close(); result.append(.heading(String(heading.1))) }
            else if ["---", "***", "___"].contains(line) { close(); result.append(.rule) }
            else if let item = line.firstMatch(of: #/^[-*+] (.+)/#) { close(); result.append(.item(mark: "•", depth: depth, String(item.1))) }
            else if let item = line.firstMatch(of: #/^(\d+[.)]) (.+)/#) { close(); result.append(.item(mark: String(item.1), depth: depth, String(item.2))) }
            else if line.hasPrefix(">") { close(); result.append(.quote(line.dropFirst().trimmingCharacters(in: .whitespaces))) }
            else { paragraph.append(line) }
        }
        close()
        // It is still being written.
        if let code { result.append(.code(code.joined(separator: "\n"), language)) }
        return result
    }

    private func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        var result = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
        for run in result.runs where run.inlinePresentationIntent?.contains(.code) == true {
            result[run.range].foregroundColor = style.ansi(6)
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(Self.blocks(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let text): Text(inline(text))
                case .heading(let text): Text(inline(text)).fontWeight(.bold).foregroundStyle(style.palette.tint).padding(.top, 4)
                case .quote(let text): Text(inline(text)).foregroundStyle(.secondary).padding(.leading, 14)
                    .overlay(alignment: .leading) { Rectangle().fill(.quaternary).frame(width: 2) }
                case .rule: Divider()
                case .item(let mark, let depth, let text):
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(verbatim: String(repeating: "  ", count: depth) + mark + " ").foregroundStyle(style.palette.tint)
                        Text(inline(text))
                    }
                case .code(let text, let language): CodeBlock(text: text, language: language, style: style)
                }
            }
        }
        .lineSpacing(3).textSelection(.enabled)
        // Longer lines are hard to follow.
        .frame(maxWidth: 100 * ("M" as NSString).size(withAttributes: [.font: style.typeface.font(style.size)]).width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct CodeBlock: View {
    let text: String
    var language = ""
    let style: TerminalStyle
    @State private var hovered = false
    @State private var copied = false

    var body: some View {
        ScrollView(.horizontal) {
            Text(CodeLanguage.of("." + language).map { style.palette.painted(text, CodeReader.spans(text, $0)) } ?? AttributedString(text)).lineSpacing(2).textSelection(.enabled).fixedSize().padding(.leading, 14).padding(.vertical, 2)
        }
        .scrollIndicators(.never).frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) { Rectangle().fill(style.palette.tint.opacity(0.5)).frame(width: 2) }
        .overlay(alignment: .topTrailing) {
            if hovered {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    copied = true
                } label: { Text(copied ? "✓ \(L("Copied"))" : L("Copy")).padding(.horizontal, 6).background(style.palette.canvas) }
                    .buttonStyle(.plain).foregroundStyle(style.palette.tint)
            }
        }
        .onHover { hovered = $0; if !$0 { copied = false } }
    }
}

import SwiftUI

/// The part of Markdown that agents use. Anything else stays readable as it was written.
struct RichText: View {
    enum Block: Equatable {
        case paragraph(String), heading(String), item(mark: String, depth: Int, String), code(String), quote(String), rule
    }
    let text: String
    let palette: Palette

    static func blocks(_ text: String) -> [Block] {
        var result: [Block] = [], paragraph: [String] = [], code: [String]?, table = false
        func close() {
            if !paragraph.isEmpty { result.append(.paragraph(paragraph.joined(separator: "\n"))) }
            paragraph = []
        }
        for row in text.components(separatedBy: "\n") {
            let line = row.trimmingCharacters(in: .whitespaces)
            let inTable = table
            table = code == nil && line.hasPrefix("|")
            if line.hasPrefix("```") {
                if let lines = code { result.append(.code(lines.joined(separator: "\n"))); code = nil } else { close(); code = [] }
                continue
            }
            if code != nil { code?.append(row); continue }
            if line.isEmpty { close(); continue }
            let depth = min(4, row.prefix { $0 == " " || $0 == "\t" }.count / 2)
            if line.hasPrefix("|") {
                close()
                if inTable, case .code(let rows) = result.last { result[result.count - 1] = .code(rows + "\n" + line) } else { result.append(.code(line)) }
            } else if let heading = line.firstMatch(of: #/^#{1,6} (.+)/#) { close(); result.append(.heading(String(heading.1))) }
            else if ["---", "***", "___"].contains(line) { close(); result.append(.rule) }
            else if let item = line.firstMatch(of: #/^[-*+] (.+)/#) { close(); result.append(.item(mark: "•", depth: depth, String(item.1))) }
            else if let item = line.firstMatch(of: #/^(\d+[.)]) (.+)/#) { close(); result.append(.item(mark: String(item.1), depth: depth, String(item.2))) }
            else if line.hasPrefix(">") { close(); result.append(.quote(line.dropFirst().trimmingCharacters(in: .whitespaces))) }
            else { paragraph.append(line) }
        }
        close()
        // It is still being written.
        if let code { result.append(.code(code.joined(separator: "\n"))) }
        return result
    }

    private func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        var result = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
        for run in result.runs where run.inlinePresentationIntent?.contains(.code) == true {
            result[run.range].font = .system(size: 13, design: .monospaced)
            result[run.range].backgroundColor = Color.primary.opacity(0.07)
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(Self.blocks(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let text): Text(inline(text))
                case .heading(let text): Text(inline(text)).font(.system(size: 16, weight: .semibold)).padding(.top, 6)
                case .quote(let text): Text(inline(text)).foregroundStyle(.secondary).padding(.leading, 12)
                    .overlay(alignment: .leading) { Rectangle().fill(.quaternary).frame(width: 3) }
                case .rule: Divider()
                case .item(let mark, let depth, let text):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(mark).foregroundStyle(.secondary).monospacedDigit()
                        Text(inline(text))
                    }.padding(.leading, CGFloat(depth) * 18)
                case .code(let text): CodeBlock(text: text, palette: palette)
                }
            }
        }
        .font(.system(size: 14.5)).lineSpacing(3.5).textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct CodeBlock: View {
    let text: String
    let palette: Palette
    @State private var hovered = false
    @State private var copied = false

    var body: some View {
        ScrollView(.horizontal) {
            Text(verbatim: text).font(.system(size: 12.5, design: .monospaced)).lineSpacing(2).textSelection(.enabled)
                .fixedSize().padding(12)
        }
        .scrollIndicators(.never).frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.sidebar, in: RoundedRectangle(cornerRadius: 9))
        .overlay(alignment: .topTrailing) {
            if hovered {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    copied = true
                } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc").frame(width: 26, height: 24) }
                    .buttonStyle(.borderless).padding(6).accessibilityLabel(L("Copy")).help(L("Copy"))
            }
        }
        .onHover { hovered = $0; if !$0 { copied = false } }
    }
}

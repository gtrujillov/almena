import SwiftUI

struct Editor: View {
    @Bindable var document: Document
    let style: TerminalStyle
    @Environment(\.dismiss) private var dismiss
    @FocusState private var writing: Bool
    @State private var discard = false
    @State private var issue: String?
    @State private var saved = false

    private func textView(in view: NSView?) -> NSTextView? {
        if let text = view as? NSTextView, text.string == document.text { return text }
        return view?.subviews.lazy.compactMap { textView(in: $0) }.first
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                FileHeading(file: document.url, modified: document.dirty)
                Spacer(minLength: 0)
                Button(L("Close")) {
                    if document.dirty { discard = true } else { dismiss() }
                }.keyboardShortcut(.cancelAction)
                Button(saved && !document.dirty ? L("Saved") : L("Save")) {
                    do { try document.save(); saved = true }
                    catch { issue = error.localizedDescription }
                }
                .buttonStyle(.borderedProminent).disabled(!document.dirty)
                .keyboardShortcut("s")
            }.padding(.horizontal, 18).padding(.vertical, 14)
            Divider()
            TextEditor(text: $document.text)
                .font(Font(style.typeface.font(style.size)))
                .foregroundStyle(style.palette.text)
                .scrollContentBackground(.hidden).padding(14).background(style.palette.canvas)
                .focused($writing).disableAutocorrection(true)
                .accessibilityLabel(L("Contents of {0}", document.url.lastPathComponent))
        }
        .onAppear {
            writing = true
            guard let start = document.start else { return }
            // The text view needs to be on screen first.
            DispatchQueue.main.async {
                guard let view = NSApp.windows.lazy.compactMap({ textView(in: $0.contentView) }).first else { return }
                view.setSelectedRange(start)
                view.scrollRangeToVisible(start)
                view.showFindIndicator(for: start)
            }
        }
        .interactiveDismissDisabled(document.dirty)
        .alert(L("Discard changes?"), isPresented: $discard) {
            Button(L("Keep editing"), role: .cancel) {}
            Button(L("Discard"), role: .destructive) { dismiss() }
        }
        .alert(L("Could not save"), isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })) {
            Button(L("OK")) { issue = nil }
        } message: { Text(issue ?? "") }
    }
}

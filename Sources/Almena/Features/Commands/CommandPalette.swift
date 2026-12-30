//
//  CommandPalette.swift
//  Almena
//
//  Created by Gonzalo Trujillo Vallejo on 29/12/2026.
//

import SwiftUI

struct CommandPalette: View {
    let work: Workspace
    let palette: Palette
    @Environment(\.openSettings) private var openSettings
    @FocusState private var searching: Bool
    @State private var query = ""
    @State private var selectedID: String?
    @State private var hoveredID: String?
    @State private var recent = UserDefaults.standard.stringArray(forKey: "recentActions") ?? []
    private var searchingText: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    private enum Reading { case now, done, failed }
    @State private var reading = Reading.now
    @State private var code: [CodeMatch] = []

    private var entries: [PaletteItem] {
        PaletteItem.ranked(PaletteItem.items(for: work, settings: { openSettings() }) + PaletteItem.code(code, in: work), query: query, recent: recent)
    }

    private func run(_ entry: PaletteItem) {
        guard case .palette = work.sheet, work.pendingAction == nil else { return }
        if entry.group == .actions {
            UserDefaults.standard.set(Array(([entry.id] + recent.filter { $0 != entry.id }).prefix(8)), forKey: "recentActions")
        }
        work.pendingAction = entry.perform
        work.sheet = nil
    }

    private func move(in results: [PaletteItem], by delta: Int) -> KeyPress.Result {
        guard !results.isEmpty else { return .handled }
        let index = results.firstIndex { $0.id == selectedID } ?? 0
        selectedID = results[(index + delta + results.count) % results.count].id
        hoveredID = nil
        return .handled
    }

    var body: some View {
        let results = entries
        let selected = results.first { $0.id == selectedID } ?? results.first
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AlmenaMark(color: palette.tint, lit: !work.inbox.isEmpty).frame(width: 28, height: 28)
                TextField(L("Search for a session, an action or a function"), text: $query)
                    .font(.system(size: 17)).textFieldStyle(.plain)
                    .focused($searching).disableAutocorrection(true)
                    .onSubmit { if let selected { run(selected) } }
                    .onKeyPress(.downArrow) { move(in: results, by: 1) }
                    .onKeyPress(.upArrow) { move(in: results, by: -1) }
                if !query.isEmpty {
                    Button { query = ""; searching = true } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }.buttonStyle(.plain).accessibilityLabel(L("Clear search"))
                }
                Button { work.sheet = nil } label: { ShortcutHint("esc") }
                    .buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel(L("Close"))
                    .help(L("Close"))
            }.padding(.horizontal, 18).frame(height: 58)
            Divider()
            if results.isEmpty {
                ContentUnavailableView {
                    Label(L("No results"), systemImage: "magnifyingglass")
                } description: {
                    Text(L("Try the name of a session, an agent or a function."))
                } actions: {
                    Button(L("Clear search")) { query = ""; searching = true }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { index, item in
                                if !searchingText && (index == 0 || item.group != results[index - 1].group) {
                                    Text(item.group.title(project: work.folder.lastPathComponent))
                                        .font(.callout.weight(.medium)).foregroundStyle(.secondary)
                                        .lineLimit(1).truncationMode(.middle)
                                        .padding(.horizontal, 12).padding(.bottom, 4)
                                        .padding(.top, index == 0 ? 2 : 12)
                                        .accessibilityAddTraits(.isHeader)
                                        .id(item.group)
                                }
                                row(item, selected: selected?.id == item.id).id(item.id)
                            }
                        }.padding(10)
                    }
                    .onChange(of: selectedID) {
                        guard let selected else { return }
                        if selected.id == results.first?.id, !searchingText { reader.scrollTo(selected.group, anchor: .top) }
                        else { reader.scrollTo(selected.id) }
                    }
                    .onChange(of: query) {
                        if let first = results.first { reader.scrollTo(first.id, anchor: .top) }
                    }
                }
            }
            Divider()
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.arrow.down")
                Text(L("Move"))
                Spacer()
                if searchingText, reading != .done {
                    Text(reading == .now ? L("Reading the code…") : L("The code could not be read")).padding(.trailing, 8)
                }
                if let selected {
                    Image(systemName: "return")
                    Text(selected.group == .sessions ? L("Go to session") : selected.group == .code ? L("Open") : L("Run"))
                }
            }
            .font(.callout).foregroundStyle(.secondary)
            .padding(.horizontal, 18).frame(height: 33)
            .accessibilityHidden(true)
        }
        .background(palette.canvas)
        .tint(palette.tint)
        .task {
            do { try await work.code.refresh(work.folder); reading = .done } catch { reading = .failed }
        }
        .task(id: "\(reading)\n\(query)") {
            // While it reads, what it knew could be from another project.
            let found = reading == .done ? await work.code.search(query) : []
            if !Task.isCancelled { code = found }
        }
        .onAppear { searching = true }
        // Until you move, the first one is chosen, also when the code arrives after the rest.
        .onChange(of: query) { selectedID = nil; hoveredID = nil }
    }

    private func row(_ item: PaletteItem, selected: Bool) -> some View {
        Button { run(item) } label: {
            HStack(spacing: 10) {
                Group {
                    if let program = item.program { ProgramGlyph(program: program) }
                    else { Image(systemName: item.icon) }
                }
                .frame(width: 20).foregroundStyle(item.attention ? palette.signal : (selected ? palette.tint : Color.secondary))
                Text(item.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                if !item.detail.isEmpty {
                    Text(item.detail).foregroundStyle(.secondary).font(.callout)
                        .lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 2)
                if item.current {
                    Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(palette.tint)
                        .accessibilityLabel(L("Current session"))
                }
                if !item.shortcut.isEmpty { ShortcutHint(item.shortcut) }
            }
            .padding(.horizontal, 11).frame(height: 34)
            .background(selected ? palette.tint.opacity(0.15) : Color.primary.opacity(hoveredID == item.id ? 0.06 : 0),
                        in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .onHover { over in
            if over { hoveredID = item.id }
            else if hoveredID == item.id { hoveredID = nil }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        
    }
}

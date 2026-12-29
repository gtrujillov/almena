//
//  SessionDetails.swift
//  Almena
//
//  Created by Gonzalo Trujillo Vallejo on 29/12/2026.
//

import SwiftUI

struct SessionDetails: View {
    let session: Session
    let save: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var note: String
    @FocusState private var editingName: Bool

    init(session: Session, save: @escaping () -> Void) {
        self.session = session
        self.save = save
        _name = State(initialValue: session.name)
        _note = State(initialValue: session.note)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 9) {
                ProgramGlyph(program: session.program)
                Text(session.program.name).font(.headline)
                Spacer()
                Label(session.folder.lastPathComponent, systemImage: "folder")
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .help(session.folder.path)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Session name")).fontWeight(.medium)
                TextField(L("Session name"), text: $name).focused($editingName)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Private note")).fontWeight(.medium)
                TextField(L("Where were you?"), text: $note, axis: .vertical)
                    .lineLimit(3...5).accessibilityLabel(L("Private note"))
                Text(L("It stays on this Mac, and you can search for it. It is deleted when you close the session."))
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button(L("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Save")) {
                    session.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    session.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
                    save()
                    dismiss()
                }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(22).frame(width: 440)
        .onAppear { editingName = true }
    }
}

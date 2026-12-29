//
//  Controls.swift
//  Almena
//
//  Created by Gonzalo Trujillo Vallejo on 29/12/2026.
//

import SwiftUI

struct ShortcutHint: View {
    let keys: String
    init(_ keys: String) { self.keys = keys }
    var body: some View {
        Text(keys)
            .font(.system(.caption, design: .rounded).weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 19)
            .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 5))
            .fixedSize().accessibilityHidden(true)
    }
}

struct ProgramGlyph: View {
    let program: Program
    var body: some View {
        Group {
            if program == .shell {
                Image(systemName: "terminal").font(.body.weight(.medium))
            } else {
                Text(String(program.name.prefix(1)).uppercased())
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .frame(width: 16, height: 16)
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(lineWidth: 1.25))
            }
        }
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
    }
}

struct FileHeading: View {
    let file: URL
    var modified = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.text").font(.title2).foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(file.lastPathComponent).font(.headline)
                    if modified {
                        Circle().fill(.tint).frame(width: 6, height: 6)
                            .accessibilityLabel(L("Unsaved changes"))
                    }
                }
                Text((file.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                    .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
            .lineLimit(1).truncationMode(.middle)
        }
        .help(file.path)
    }
}

struct SheetHeading: View {
    let title: String
    let symbol: String
    var detail = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.title3).foregroundStyle(.tint).accessibilityHidden(true)
            Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if !detail.isEmpty { Text(detail).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
            Spacer(minLength: 8)
            Button { dismiss() } label: { ShortcutHint("esc") }
                .buttonStyle(.plain).keyboardShortcut(.cancelAction)
                .accessibilityLabel(L("Close")).help(L("Close"))
        }
        .padding(.horizontal, 20).frame(height: 56)
    }
}

/// How long someone has been waiting: "now", "4 min", "2 h".
struct WaitingTime: View {
    let since: Date
    var body: some View {
        TimelineView(.periodic(from: .now, by: 20)) { context in
            Text(Self.text(context.date.timeIntervalSince(since))).monospacedDigit()
        }
    }
    static func text(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 1 { return L("now") }
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h"
    }
}

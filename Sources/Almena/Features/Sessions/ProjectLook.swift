import SwiftUI

/// Colors to tell projects apart. Amber is missing on purpose: it only means that someone needs you.
enum ProjectColor: String, Codable, CaseIterable {
    case blue, violet, pink, red, teal, green, graphite

    var name: String {
        switch self {
        case .blue: return L("Blue")
        case .violet: return L("Violet")
        case .pink: return L("Pink")
        case .red: return L("Red")
        case .teal: return L("Teal")
        case .green: return L("Green")
        case .graphite: return L("Graphite")
        }
    }
    private var rgb: Int {
        switch self {
        case .blue: return 0x3b72e8
        case .violet: return 0x8457e0
        case .pink: return 0xcf4a94
        case .red: return 0xcc4444
        case .teal: return 0x16808c
        case .green: return 0x2f8550
        case .graphite: return 0x6a7180
        }
    }
    var color: Color { Color(nsColor: NSColor(rgb: rgb)) }
}

/// How the user recognizes a project. It never changes the folder.
struct ProjectLook: Codable, Equatable {
    let folder: URL
    var name = ""
    var emoji = ""
    var color: ProjectColor?
    var pinned = false
    var isPlain: Bool { name.isEmpty && emoji.isEmpty && color == nil && !pinned }

    /// The last emoji of a text, so that typing another one replaces it.
    static func emoji(in text: String) -> String {
        text.last { character in
            guard let first = character.unicodeScalars.first else { return false }
            return first.properties.isEmojiPresentation || first.properties.isEmoji && character.unicodeScalars.count > 1
        }.map(String.init) ?? ""
    }
}

struct ProjectBadge: View {
    let look: ProjectLook
    var size: CGFloat = 20

    var body: some View {
        Group {
            if !look.emoji.isEmpty {
                Text(look.emoji).font(.system(size: size * 0.62)).foregroundStyle(Color.primary)
                    .frame(width: size, height: size)
                    .background((look.color?.color ?? .primary).opacity(look.color == nil ? 0.07 : 0.55), in: RoundedRectangle(cornerRadius: size * 0.28))
            } else if let color = look.color {
                Image(systemName: "folder.fill").font(.system(size: size * 0.48)).foregroundStyle(.white)
                    .frame(width: size, height: size).background(color.color, in: RoundedRectangle(cornerRadius: size * 0.28))
            } else {
                Image(systemName: "folder").frame(width: size, height: size)
            }
        }.accessibilityHidden(true)
    }
}

struct ProjectDetails: View {
    let folder: URL
    let work: Workspace
    @State private var look: ProjectLook
    @Environment(\.dismiss) private var dismiss
    @FocusState private var naming: Bool
    private static let offers = ["🚀", "🛒", "📱", "🌐", "🔧", "🧪", "📦", "🎨"]

    init(folder: URL, work: Workspace) {
        self.folder = folder
        self.work = work
        _look = State(initialValue: work.look(folder))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 11) {
                ProjectBadge(look: look, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(look.name.isEmpty ? folder.lastPathComponent : look.name).font(.headline)
                    Text((folder.path as NSString).abbreviatingWithTildeInPath).font(.callout).foregroundStyle(.secondary)
                }.lineLimit(1).truncationMode(.middle)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Name")).fontWeight(.medium)
                TextField(folder.lastPathComponent, text: $look.name).focused($naming).accessibilityLabel(L("Name"))
                Text(L("Only in Almena. The folder keeps its name.")).font(.callout).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(L("Color")).fontWeight(.medium)
                HStack(spacing: 10) {
                    swatch(nil)
                    ForEach(ProjectColor.allCases, id: \.self) { swatch($0) }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(L("Emoji")).fontWeight(.medium)
                HStack(spacing: 5) {
                    TextField("", text: Binding(get: { look.emoji }, set: { look.emoji = ProjectLook.emoji(in: $0) }))
                        .frame(width: 42).multilineTextAlignment(.center).accessibilityLabel(L("Emoji"))
                        .help(L("Press ⌃⌘Space here to see all of them"))
                    ForEach(Self.offers, id: \.self) { emoji in
                        Button { look.emoji = look.emoji == emoji ? "" : emoji } label: {
                            Text(emoji).font(.title3).frame(width: 30, height: 28)
                                .background(.primary.opacity(look.emoji == emoji ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 7))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(look.emoji == emoji ? .isSelected : [])
                    }
                }
                Text(L("Press ⌃⌘Space in the field to see all of them")).font(.callout).foregroundStyle(.secondary)
            }
            Toggle(L("Keep it pinned at the top, even without sessions"), isOn: $look.pinned)
            HStack {
                if !look.isPlain { Button(L("Reset")) { look = ProjectLook(folder: folder) } }
                Spacer()
                Button(L("Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("Save")) { work.set(look); dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(.roundedBorder).padding(22).frame(width: 440)
        .onAppear { naming = true }
    }

    private func swatch(_ color: ProjectColor?) -> some View {
        Button { look.color = color } label: {
            ZStack {
                if let color { Circle().fill(color.color) } else {
                    Circle().strokeBorder(.secondary.opacity(0.5), lineWidth: 1.5)
                    Image(systemName: "nosign").font(.caption).foregroundStyle(.secondary)
                }
                if look.color == color, color != nil { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) }
            }
            .frame(width: 24, height: 24).padding(3)
            .overlay(Circle().strokeBorder(.primary.opacity(look.color == color ? 0.55 : 0), lineWidth: 1.5))
            .contentShape(Circle())
        }
        .buttonStyle(.plain).help(color?.name ?? L("No color")).accessibilityLabel(color?.name ?? L("No color"))
        .accessibilityAddTraits(look.color == color ? .isSelected : [])
    }
}

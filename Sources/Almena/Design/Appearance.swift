//
//  Appearance.swift
//  Almena
//
//  Created by Gonzalo Trujillo Vallejo on 29/12/2026.
//

import SwiftUI

enum Appearance: String, CaseIterable {
    case system, light, dark
    var scheme: ColorScheme? { self == .system ? nil : (self == .dark ? .dark : .light) }
    var name: String { self == .system ? L("System") : (self == .dark ? L("Dark") : L("Light")) }
}

enum SidebarMode: String, CaseIterable {
    case automatic, visible, hidden
    var name: String { self == .automatic ? L("Automatic") : (self == .visible ? L("Visible") : L("Hidden")) }
}

enum Typeface: String, CaseIterable {
    case system = "SF Mono", menlo = "Menlo", monaco = "Monaco"

    func font(_ size: Int) -> NSFont {
        let fallback = NSFont.monospacedSystemFont(ofSize: CGFloat(size), weight: .regular)
        guard self != .system else { return fallback }
        return NSFont(name: rawValue, size: CGFloat(size)) ?? fallback
    }
}

enum Theme: String, CaseIterable {
    case almena, forest, clay
    var name: String { self == .almena ? "Almena" : (self == .forest ? L("Pine") : L("Clay")) }

    func palette(_ scheme: ColorScheme) -> Palette {
        let dark = scheme == .dark
        switch self {
        case .almena:
            return Palette(dark: dark, paper: dark ? 0x11161f : 0xfbfbf9,
                           ink: dark ? 0xe4e8ef : 0x1e2633, accent: dark ? 0x9dbbff : 0x2c55b8)
        case .forest:
            return Palette(dark: dark, paper: dark ? 0x111c1b : 0xf6faf7,
                           ink: dark ? 0xd9eee7 : 0x17362f, accent: dark ? 0x78dfbc : 0x107158)
        case .clay:
            return Palette(dark: dark, paper: dark ? 0x211c1a : 0xfff9f1,
                           ink: dark ? 0xf2e5d7 : 0x3c3028, accent: dark ? 0xffb18d : 0xad4825)
        }
    }
}

extension NSColor {
    convenience init(rgb: Int) {
        self.init(srgbRed: CGFloat(rgb >> 16 & 255) / 255,
                  green: CGFloat(rgb >> 8 & 255) / 255,
                  blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}

struct Palette: Equatable {
    let dark: Bool
    let paper: Int
    let ink: Int
    let accent: Int
    var tint: Color { Color(nsColor: NSColor(rgb: accent)) }
    var canvas: Color { Color(nsColor: NSColor(rgb: paper)) }
    var text: Color { Color(nsColor: NSColor(rgb: ink)) }
    /// Reserved for one meaning: someone needs you.
    var signal: Color { Color(nsColor: NSColor(rgb: dark ? 0xffb547 : 0x9c5300)) }
    var added: Color { Color(nsColor: NSColor(rgb: ansi[2])) }
    var removed: Color { Color(nsColor: NSColor(rgb: ansi[1])) }
    var sidebar: Color {
        let surface = NSColor(rgb: paper)
        let blend = NSColor(rgb: dark ? 0xffffff : accent)
        return Color(nsColor: surface.blended(withFraction: dark ? 0.035 : 0.046, of: blend) ?? surface)
    }

    // Conserve ANSI indices while keeping dark and light text legible on tinted paper.
    var ansi: [Int] {
        dark
            ? [0x45495b, 0xff868a, 0x84d8a4, 0xebc477, 0x88b6ff, 0xd39bff, 0x6ed4df, ink,
               0x9ca1b3, 0xffa4a4, 0xa2efbd, 0xffda92, 0xb0ccff, 0xe6baff, 0x93eaf4, 0xffffff]
            : [0x242633, 0xb7293b, 0x107148, 0x855600, 0x2257b1, 0x8739a4, 0x036977, 0xd0d0d5,
               0x666677, 0xa62127, 0x0b6937, 0x865400, 0x2744b4, 0x9a2875, 0x006276, 0xffffff]
    }
}

struct TerminalStyle: Equatable {
    let palette: Palette
    let typeface: Typeface
    let size: Int
    let metaKey: Bool

    func fitsSidebar(in width: CGFloat, compact: Bool, sidebar: CGFloat = WorkspaceLayout.sidebarWidth) -> Bool {
        let font = typeface.font(size)
        let column = ceil(("M" as NSString).size(withAttributes: [.font: font]).width)
        let gutters: CGFloat = compact ? 16 : 40
        return width >= sidebar + 1 + gutters + 80 * column
    }
}

enum WorkspaceLayout {
    static let sidebarWidth: CGFloat = 244, filesWidth: CGFloat = 260, reviewWidth: CGFloat = 460

    /// A file needs as much room as the window can give.
    static func editorSize(in window: CGSize) -> CGSize {
        CGSize(width: min(1300, max(520, window.width - 64)), height: min(1000, max(330, window.height - 50)))
    }

    static func sheetSize(in window: CGSize) -> CGSize {
        CGSize(width: min(810, max(520, window.width - 64)),
               height: min(590, max(330, window.height - 70)))
    }
}

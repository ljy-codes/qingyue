import AppKit
import Foundation

@main
struct ThemeTests {
    private static var checks = 0

    static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        try expect(ReaderThemeID.allCases.count == 7, "seven color themes")
        try checkClassicFreeze()
        try checkCandidatePalettes()
        let classicDark = ReaderThemeCatalog.definition(for: .classic, dark: true)
        try expect(classicDark.editor == 0x3C3C3C && classicDark.window == 0x2B2D31 && classicDark.panel == 0x34363B,
                   "classic uses the confirmed neutral gray reading, window, and panel colors")
        try expect(classicDark.panel2 == 0x383B40 && classicDark.main == 0x33353A && classicDark.hover == 0x3F4146,
                   "classic secondary surfaces share the brighter gray hierarchy")
        for id in ReaderThemeID.allCases {
            for dark in [false, true] {
                let theme = ReaderTheme(id: id, dark: dark)
                let mode = dark ? "dark" : "light"
                let body = theme.text.readerContrastRatio(with: theme.editor)
                let muted = theme.muted.readerContrastRatio(with: theme.panel)
                let accent = theme.accent.readerContrastRatio(with: theme.editor)
                let accentText = theme.accentText.readerContrastRatio(with: theme.editor)
                let accentForeground = theme.accentForeground.readerContrastRatio(with: theme.accent)
                let mainText = theme.text.readerContrastRatio(with: theme.main)
                let hoverText = theme.text.readerContrastRatio(with: theme.hover)
                try expect(body >= 4.5, "\(id.rawValue) \(mode) body contrast \(body)")
                try expect(muted >= 4.5, "\(id.rawValue) \(mode) muted contrast \(muted)")
                try expect(accent >= 3.0, "\(id.rawValue) \(mode) accent contrast \(accent)")
                try expect(accentText >= 4.5, "\(id.rawValue) \(mode) accentText contrast \(accentText)")
                try expect(accentForeground >= 4.5, "\(id.rawValue) \(mode) accentForeground contrast \(accentForeground)")
                try expect(mainText >= 4.5, "\(id.rawValue) \(mode) main/text contrast \(mainText)")
                try expect(hoverText >= 4.5, "\(id.rawValue) \(mode) hover/text contrast \(hoverText)")
                if id != .classic { try checkNewTheme(theme, context: "\(id.rawValue) \(mode)") }
                try expect(theme.window != theme.panel && theme.window != theme.editor, "\(id.rawValue) \(mode) surface hierarchy")
            }
        }
        try expect(ReaderTheme(dark: false, warmPaper: true).id == .coffee, "warm paper migrates to coffee")
        let legacyWarm = ReaderTheme(dark: true, warmPaper: true)
        try expect(legacyWarm.id == .coffee && legacyWarm.dark == false, "legacy warm paper stays light regardless of stored dark flag")
        try expect(legacyWarm.editor.readerContrastRatio(with: legacyWarm.text) >= 4.5, "legacy warm paper keeps readable text")
        try expect(ReaderTheme(dark: true).id == .classic, "legacy dark stays classic")
        try expect(ReaderThemeID.stored("coffee") == .coffee, "theme identifier restores")
        try expect(ReaderThemeID.stored(nil, legacy: "WarmPaper") == .coffee, "legacy warm paper setting migrates")
        try expect(ReaderThemeID.stored(nil, legacy: "Dark") == .classic, "legacy dark setting migrates")
        try expect(ReaderThemeID.stored("unknown", legacy: nil) == .classic, "unknown setting falls back")
        for id in ReaderThemeID.allCases {
            try expect(ReaderThemeID.stored(id.rawValue) == id, "\(id.rawValue) roundtrips")
            try expect(id.swatches.count == 5 && !id.label.isEmpty && !id.detail.isEmpty, "\(id.rawValue) has a usable card")
        }
        print("ThemeTests: \(checks) checks passed")
    }

    private static func checkClassicFreeze() throws {
        // Snapshot every stored role, including nil fallbacks, rather than only
        // the six visible gray surfaces. New-theme options must not affect it.
        let expected: [(Bool, [UInt32?])] = [
            (false, [0xF6F4EF, 0xEFEAE2, 0xF8FAFC, 0x262A2F, 0x6B6A66, 0xD8D1C5,
                     0x2F6FDB, 0xD7E5FA, 0xA64A0A, 0x087563, 0x175BB5, 0x5C6D59,
                     0xE6F0FA, 0xF3EDE4, 0x175BB5, 0xA95A00, 0x19764E, nil, nil]),
            (true, [0x2B2D31, 0x34363B, 0x3C3C3C, 0xE8E2D8, 0xBEB8AE, 0x4B4D52,
                    0x4F86F7, 0x355A91, 0xFFD39A, 0x82DFC9, 0x8DC5FF, 0xC3C9BF,
                    0x33353A, 0x3F4146, 0x8DC5FF, 0xFFC078, 0x7BDEB3, 0x383B40, nil])
        ]
        for (dark, values) in expected {
            let d = ReaderThemeCatalog.definition(for: .classic, dark: dark)
            let actual: [UInt32?] = [d.window, d.panel, d.editor, d.text, d.muted, d.border,
                                    d.accent, d.selection, d.string, d.number, d.key, d.comment,
                                    d.main, d.hover, d.accentText, d.unsaved, d.saved, d.panel2, d.accentForeground]
            try expect(actual == values, "classic \(dark) preserves every stored token and fallback")
            let theme = ReaderTheme(id: .classic, dark: dark)
            try expect(theme.button == theme.panel && theme.tabSelected == theme.panel,
                       "classic button and selected-tab faces stay unchanged")
            try expect(rgb(theme.accentForeground) == (dark ? 0x11141A : 0xFFFFFF),
                       "classic computed emphasis foreground stays unchanged")
        }
        let panel2 = ReaderTheme(id: .classic, dark: false).panel2.usingColorSpace(.sRGB)!
        try expect(abs(panel2.redComponent - 243.5 / 255) < 0.000001 &&
                   abs(panel2.greenComponent - 242.0 / 255) < 0.000001 &&
                   abs(panel2.blueComponent - 239.0 / 255) < 0.000001,
                   "classic light secondary panel keeps its original precise blend")
        try expect(ReaderThemeID.classic.swatches == [0x2B2D31, 0x34363B, 0x3C3C3C, 0x4F86F7, 0xE8E2D8],
                   "classic legacy color strip stays unchanged")
    }

    private static func checkCandidatePalettes() throws {
        // Reviewed proposal: window, panel, editor, text, muted, accent,
        // accent foreground and selection, for each persistent theme ID.
        let candidates: [(ReaderThemeID, String, [UInt32], [UInt32])] = [
            (.coffee, "燕麦暖纸",
             [0xF3EEE7, 0xE9E1D6, 0xFBF7F0, 0x37302A, 0x695A4D, 0x955C36, 0xFFFFFF, 0xE7D9C6],
             [0x211D19, 0x2B2520, 0x29231E, 0xEEE3D6, 0xBBAA98, 0xD7A37C, 0x211D19, 0x554131]),
            (.celadon, "松烟青瓷",
             [0xF0F3EF, 0xE4EBE2, 0xFAFBF7, 0x29372F, 0x54665A, 0x35654B, 0xFFFFFF, 0xD5E5D6],
             [0x19211D, 0x222D26, 0x202922, 0xE1EADF, 0xA6BAAA, 0x94C3A0, 0x19211D, 0x354B3A]),
            (.seaSalt, "雾港海盐",
             [0xEDF2F5, 0xE0E8EE, 0xF8FBFC, 0x253540, 0x526575, 0x386783, 0xFFFFFF, 0xD5E5EF],
             [0x19232C, 0x22303B, 0x202B35, 0xDFE9EF, 0xA5B8C6, 0x98C0DC, 0x19232C, 0x354D60]),
            (.mistPurple, "暮藤烟紫",
             [0xF1EFF4, 0xE6E0EC, 0xFBF9FD, 0x352F40, 0x685C75, 0x72558D, 0xFFFFFF, 0xE5DBEE],
             [0x231F29, 0x2D2736, 0x2A2432, 0xEAE3F1, 0xB9AAC8, 0xC5ACDF, 0x231F29, 0x4E3E60]),
            (.inkBlue, "深海微光",
             [0xEEF2F7, 0xE0E7F0, 0xF8FAFE, 0x25334B, 0x52627B, 0x375D9B, 0xFFFFFF, 0xD9E4F5],
             [0x141E30, 0x1D2A41, 0x1A263B, 0xE0E8F5, 0xA6B6D0, 0xA6C2F1, 0x141E30, 0x344D73]),
            (.paper, "月白极简",
             [0xF2F3F2, 0xE6E9E7, 0xFCFDFC, 0x2E3532, 0x59655F, 0x4D6659, 0xFFFFFF, 0xDFE7E1],
             [0x202321, 0x2B302D, 0x272C29, 0xE7ECE8, 0xB3BEB6, 0xAEC7B7, 0x202321, 0x3E5045])
        ]
        try expect(ReaderThemeID.allCases.map(\.rawValue) == ["classic", "coffee", "celadon", "seaSalt", "mistPurple", "inkBlue", "paper"],
                   "all persisted IDs and ordering remain compatible")
        for (id, name, light, dark) in candidates {
            try expect(id.label == name, "reviewed theme name: \(id.rawValue)")
            for (mode, expected) in [(false, light), (true, dark)] {
                let theme = ReaderTheme(id: id, dark: mode)
                let actual = [theme.window, theme.panel, theme.editor, theme.text, theme.muted,
                              theme.accent, theme.accentForeground, theme.selection].map(rgb)
                try expect(actual == expected, "\(id.rawValue) \(mode) matches the reviewed palette")
            }
            try expect(id.swatches(dark: false) != id.swatches(dark: true),
                       "\(id.rawValue) color strips have actual light/dark variants")
        }
    }

    private static func checkNewTheme(_ theme: ReaderTheme, context: String) throws {
        let surfaces: [(String, NSColor)] = [("window", theme.window), ("panel", theme.panel),
                                           ("editor", theme.editor), ("main", theme.main),
                                           ("panel2", theme.panel2), ("hover", theme.hover)]
        for (name, background) in surfaces {
            for (role, foreground) in [("text", theme.text), ("muted", theme.muted),
                                       ("saved", theme.saved), ("unsaved", theme.unsaved),
                                       ("link", theme.accentText)] {
                try expect(foreground.readerContrastRatio(with: background) >= 4.5,
                           "\(context) \(role) remains readable on \(name)")
            }
        }
        try expect(theme.text.readerContrastRatio(with: theme.selection) >= 4.5,
                   "\(context) selected text stays readable")
        try expect(theme.accentText.readerContrastRatio(with: theme.selection) >= 4.5,
                   "\(context) selected navigation links stay readable")
        for background in [theme.editor, theme.panel] {
            try expect(theme.border.readerContrastRatio(with: background) >= 3,
                       "\(context) control outlines remain identifiable")
        }
        for (role, foreground) in [("string", theme.palette.string), ("number", theme.palette.number),
                                   ("key", theme.palette.key), ("comment", theme.palette.comment)] {
            try expect(foreground.readerContrastRatio(with: theme.editor) >= 4.5,
                       "\(context) \(role) syntax remains readable")
        }
        let codeBackground = theme.muted.readerMixed(with: theme.editor, fraction: 0.91)
        try expect(theme.palette.string.readerContrastRatio(with: codeBackground) >= 4.5,
                   "\(context) inline code remains readable on the actual tinted background")
        let layers = [theme.window, theme.panel, theme.editor, theme.main, theme.panel2, theme.hover].map(rgb)
        try expect(Set(layers).count == layers.count, "\(context) has distinct surface roles")
    }

    private static func rgb(_ color: NSColor) -> UInt32 {
        let rgb = color.usingColorSpace(.sRGB)!
        return UInt32((rgb.redComponent * 255).rounded()) << 16 |
            UInt32((rgb.greenComponent * 255).rounded()) << 8 |
            UInt32((rgb.blueComponent * 255).rounded())
    }

    private static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        guard try condition() else { throw NSError(domain: "ThemeTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
        checks += 1
    }
}

import AppKit
import Foundation

@main
struct ThemeTests {
    private static var checks = 0

    static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        try expect(ReaderThemeID.allCases.count == 4, "four color themes")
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
        try expect(ReaderThemeID.stored("mistPurple") == .coffee, "old mist purple identifier migrates to coffee")
        try expect(ReaderThemeID.stored("warmpaper") == .coffee, "old warm paper identifier migrates to coffee")
        try expect(ReaderThemeID.stored("seaSalt") == .paper, "old sea salt identifier migrates to paper")
        try expect(ReaderThemeID.stored("inkBlue") == .paper, "old ink blue identifier migrates to paper")
        try expect(ReaderThemeID.stored(nil, legacy: "WarmPaper") == .coffee, "legacy warm paper setting migrates")
        try expect(ReaderThemeID.stored(nil, legacy: "mistPurple") == .coffee, "legacy mist purple setting migrates")
        try expect(ReaderThemeID.stored(nil, legacy: "seaSalt") == .paper, "legacy sea salt setting migrates")
        try expect(ReaderThemeID.stored(nil, legacy: "inkBlue") == .paper, "legacy ink blue setting migrates")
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
            (.coffee, "暖纸书页",
             [0xF2EDE3, 0xEAE4D7, 0xFAF7F0, 0x2E2925, 0x665E55, 0xA3522D, 0xFFFFFF, 0xEAE0CE],
             [0x22201E, 0x2A2724, 0x2F2C28, 0xE6DFD3, 0xA49B8F, 0xD68C60, 0x1F1C19, 0x524438]),
            (.celadon, "竹影柔绿",
             [0xECF1EC, 0xE4EBE4, 0xF5F8F4, 0x243028, 0x57675C, 0x2E6D53, 0xFFFFFF, 0xD8E7DC],
             [0x1E2320, 0x252C28, 0x2B332E, 0xDDE5DF, 0x98A89D, 0x76B597, 0x1A201D, 0x394E43]),
            (.paper, "素墨极简",
             [0xF4F4F5, 0xECECEE, 0xFFFFFF, 0x222428, 0x61656D, 0x2E5C9A, 0xFFFFFF, 0xE3ECF7],
             [0x1B1C1E, 0x222427, 0x26282B, 0xE2E4E8, 0x9499A3, 0x7BA4D9, 0x181A1D, 0x324359])
        ]
        try expect(ReaderThemeID.allCases.map(\.rawValue) == ["classic", "coffee", "celadon", "paper"],
                   "simplified persisted IDs and ordering")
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
        let panelBorder = theme.border.readerContrastRatio(with: theme.panel)
        let editorBorder = theme.border.readerContrastRatio(with: theme.editor)
        try expect(panelBorder >= 1.25, "\(context) control border remains distinguishable on panel (\(panelBorder))")
        try expect(editorBorder >= 1.25 && editorBorder <= 1.55,
                   "\(context) reading border stays subtle on editor (\(editorBorder))")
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

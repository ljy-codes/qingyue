import Foundation

/// A rhythm changes the effective reading layout without replacing the user's
/// saved font, spacing, or width preferences.
enum ReadingRhythm: String, CaseIterable {
    case still, loom, ink

    static let preferenceKey = "homeRhythm"

    static func stored(in defaults: UserDefaults) -> ReadingRhythm {
        defaults.string(forKey: preferenceKey).flatMap(ReadingRhythm.init(rawValue:)) ?? .still
    }

    @discardableResult
    func persist(in defaults: UserDefaults) -> Bool {
        guard defaults.string(forKey: Self.preferenceKey) != rawValue else { return false }
        defaults.set(rawValue, forKey: Self.preferenceKey)
        return true
    }

    func typography(in defaults: UserDefaults) -> ReadingTypography {
        if self == .ink {
            return ReadingTypography(fontName: "Songti SC", lineSpacing: 10, paragraphSpacing: 18, width: 680)
        }
        return ReadingTypography.base(in: defaults)
    }
}

struct ReadingTypography: Equatable {
    var fontName: String
    var lineSpacing: CGFloat
    var paragraphSpacing: CGFloat
    var width: CGFloat

    // Preserve the reader's existing full-width default on startup and when
    // leaving paper rhythm, including when no width has ever been saved.
    static let defaultWidth: CGFloat = 1_000_000

    static func base(in defaults: UserDefaults) -> ReadingTypography {
        ReadingTypography(fontName: defaults.string(forKey: "readingFont") ?? "PingFang SC",
                          lineSpacing: CGFloat(defaults.object(forKey: "lineSpacing") as? Double ?? 6),
                          paragraphSpacing: CGFloat(defaults.object(forKey: "paragraphSpacing") as? Double ?? 13),
                          width: CGFloat(defaults.object(forKey: "readingWidth") as? Double ?? Double(defaultWidth)))
    }
}

import Foundation

@main
struct ReadingRhythmTests {
    private static var checks = 0

    static func main() throws {
        let suite = "qingyue-rhythm-tests-" + UUID().uuidString
        let defaults = RhythmTestDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        for value: Any? in [nil, "", "unknown", "INK", 42, true, ["ink"]] {
            defaults.set(value, forKey: ReadingRhythm.preferenceKey)
            let before = defaults.persistentDomain(forName: suite) ?? [:]
            defaults.writes = 0
            try expect(ReadingRhythm.stored(in: defaults) == .still, "missing or invalid rhythm falls back to quiet reading")
            try expect(defaults.writes == 0 && NSDictionary(dictionary: before).isEqual(to: defaults.persistentDomain(forName: suite) ?? [:]), "fallback never repairs or writes preferences during restoration")
        }
        for rhythm in ReadingRhythm.allCases {
            defaults.set(rhythm.rawValue, forKey: ReadingRhythm.preferenceKey)
            defaults.writes = 0
            try expect(ReadingRhythm.stored(in: defaults) == rhythm, "each valid rhythm restores its own selection")
            try expect(!rhythm.persist(in: defaults) && defaults.writes == 0, "persisting the existing rhythm performs no duplicate write")
        }
        defaults.set("still", forKey: ReadingRhythm.preferenceKey)

        defaults.removeObject(forKey: "readingFont")
        defaults.removeObject(forKey: "lineSpacing")
        defaults.removeObject(forKey: "paragraphSpacing")
        defaults.removeObject(forKey: "readingWidth")
        let initial = ReadingTypography.base(in: defaults)
        try expect(initial == ReadingTypography(fontName: "PingFang SC", lineSpacing: 6, paragraphSpacing: 13, width: 680), "missing base preferences use the comfortable 680pt default reading width")
        try expect(ReadingRhythm.still.typography(in: defaults) == initial && ReadingRhythm.loom.typography(in: defaults) == initial, "quiet and weaving use the same startup and return defaults")
        _ = ReadingRhythm.ink.typography(in: defaults)
        try expect(ReadingRhythm.still.typography(in: defaults).width == initial.width && defaults.object(forKey: "readingWidth") == nil, "entering and leaving paper does not invent a stored width")

        defaults.set("system", forKey: "readingFont")
        defaults.set(12.0, forKey: "lineSpacing")
        defaults.set(21.0, forKey: "paragraphSpacing")
        defaults.set(840.0, forKey: "readingWidth")
        let custom = ReadingTypography(fontName: "system", lineSpacing: 12, paragraphSpacing: 21, width: 840)
        let beforePaper = defaults.persistentDomain(forName: suite) ?? [:]
        defaults.writes = 0
        let paper = ReadingRhythm.ink.typography(in: defaults)
        try expect(paper == ReadingTypography(fontName: "Songti SC", lineSpacing: 10, paragraphSpacing: 18, width: 680), "paper applies its effective layout")
        try expect(ReadingRhythm.still.typography(in: defaults) == custom && ReadingRhythm.loom.typography(in: defaults) == custom, "leaving paper restores every custom base setting")
        try expect(defaults.writes == 0 && NSDictionary(dictionary: beforePaper).isEqual(to: defaults.persistentDomain(forName: suite) ?? [:]), "effective layouts leave all saved preferences untouched")
        try expect(ReadingRhythm.ink.persist(in: defaults) && defaults.writes == 1, "a deliberate changed selection writes only its rhythm once")
        try expect(ReadingRhythm.still.typography(in: defaults) == custom, "saving a rhythm does not overwrite the underlying custom layout")
        print("ReadingRhythmTests: \(checks) checks passed")
    }

    private static func expect(_ condition: Bool, _ message: String) throws {
        guard condition else { throw NSError(domain: "ReadingRhythmTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
        checks += 1
    }
}

private final class RhythmTestDefaults: UserDefaults {
    var writes = 0
    override func set(_ value: Any?, forKey defaultName: String) {
        writes += 1
        super.set(value, forKey: defaultName)
    }
}

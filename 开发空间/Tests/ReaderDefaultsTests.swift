import Foundation
import Darwin

@main
struct ReaderDefaultsTests {
    private static var checks = 0

    static func main() throws {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-preference-isolation-" + UUID().uuidString, isDirectory: true)
        let firstRoot = temporary.appendingPathComponent("first"), secondRoot = temporary.appendingPathComponent("second")
        let standard = UserDefaults.standard
        let originalArguments = standard.volatileDomain(forName: UserDefaults.argumentDomain)
        let originalEnvironment = ProcessInfo.processInfo.environment["QINGYUE_SUPPORT_DIRECTORY"]
        let domain = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName
        guard domain != "local.xiaoyu.LightReader" else { fatalError("Isolation tests must never run in the installed application preferences domain") }
        let originalPersistent = standard.persistentDomain(forName: domain)
        defer {
            if let originalPersistent { standard.setPersistentDomain(originalPersistent, forName: domain) }
            else { standard.removePersistentDomain(forName: domain) }
            standard.setVolatileDomain(originalArguments, forName: UserDefaults.argumentDomain)
            ReaderDefaults.removeIsolatedDomain(for: firstRoot)
            ReaderDefaults.removeIsolatedDomain(for: secondRoot)
            if let originalEnvironment { setenv("QINGYUE_SUPPORT_DIRECTORY", originalEnvironment, 1) }
            else { unsetenv("QINGYUE_SUPPORT_DIRECTORY") }
        }
        unsetenv("QINGYUE_SUPPORT_DIRECTORY")
        standard.setVolatileDomain([:], forName: UserDefaults.argumentDomain)
        try expect(ReaderDefaults.make() === standard, "normal app startup preserves its existing preferences domain")

        standard.set(["/fixture/user-document.md"], forKey: "recent")
        standard.set(["/fixture/user-document.md": [0.0, 0, 0, 0, 0, 1, 45]], forKey: "positions")
        standard.set("Paper", forKey: "readerThemeID")
        standard.set("/fixture/user-workspace", forKey: "workspaceRoot")
        let baseline = standard.persistentDomain(forName: domain)! as NSDictionary
        let first = ReaderDefaults.make(supportDirectory: firstRoot)
        try expect(first.stringArray(forKey: "recent") == nil && first.dictionary(forKey: "positions") == nil,
                   "an isolated data root does not inherit normal recent files or reading positions")
        try expect(first.string(forKey: "readerThemeID") == nil && first.string(forKey: "workspaceRoot") == nil,
                   "an isolated root starts without the user's theme or workspace")

        first.set(["/fixture/test-document.md"], forKey: "recent")
        first.set(["/fixture/test-document.md": [0.0, 0, 0, 0, 0, 1, 10]], forKey: "positions")
        first.set("Coffee", forKey: "readerThemeID")
        first.set("/fixture/test-workspace", forKey: "workspaceRoot")
        first.set(["/fixture/favorite"], forKey: "workspaceFavorites")
        first.set("saved-frame", forKey: ReaderDefaults.frameKey)
        ReaderDefaults.setNavigationVisible(false, in: first)
        let second = ReaderDefaults.make(supportDirectory: secondRoot)
        for key in ["recent", "positions", "readerThemeID", "workspaceRoot", "workspaceFavorites", ReaderDefaults.frameKey, ReaderDefaults.navigationVisibleKey] {
            try expect(second.object(forKey: key) == nil, "second data root remains separate: " + key)
        }
        let reopened = ReaderDefaults.make(supportDirectory: firstRoot.appendingPathComponent(".", isDirectory: true))
        try expect(reopened.stringArray(forKey: "recent") == ["/fixture/test-document.md"], "the same normalized data root restores its own recent files")
        try expect(reopened.string(forKey: "readerThemeID") == "Coffee", "the same root restores its own display settings")
        try expect(reopened.string(forKey: ReaderDefaults.frameKey) == "saved-frame", "window geometry is restored from the root's preferences")
        try expect(!ReaderDefaults.navigationVisible(in: reopened), "the same root restores its collapsed page navigation")
        try expect(ReaderDefaults.navigationVisible(in: second), "a separate root retains default visible navigation")
        try expect(standard.persistentDomain(forName: domain).map { baseline.isEqual(to: $0) } == true,
                   "isolated recent, positions, theme, workspace, favorites and frame writes leave normal preferences unchanged")

        standard.setVolatileDomain(["fontSize": 14.0, "dark": true, "recent": [String]()], forName: UserDefaults.argumentDomain)
        let withArguments = ReaderDefaults.make(supportDirectory: firstRoot)
        try expect(withArguments.double(forKey: "fontSize") == 14 && withArguments.bool(forKey: "dark"), "test argument defaults remain available as defaults")
        withArguments.set(19.0, forKey: "fontSize"); withArguments.set(false, forKey: "dark")
        try expect(withArguments.double(forKey: "fontSize") == 19 && !withArguments.bool(forKey: "dark"), "scoped writes override test fallback values")
        try expect(standard.double(forKey: "fontSize") == 14 && standard.bool(forKey: "dark"), "scoped changes do not modify the process test configuration")

        setenv("QINGYUE_SUPPORT_DIRECTORY", firstRoot.path, 1)
        try expect(ReaderDefaults.make().stringArray(forKey: "recent") == ["/fixture/test-document.md"], "the environment data root selects the same isolated preferences")
        try expect(ReaderDefaults.make(supportDirectory: secondRoot).stringArray(forKey: "recent") == [], "an explicit root takes precedence over the environment root")
        print("ReaderDefaultsTests: \(checks) checks passed")
    }

    private static func expect(_ value: Bool, _ message: String) throws {
        guard value else { throw NSError(domain: "ReaderDefaultsTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
        checks += 1
    }
}

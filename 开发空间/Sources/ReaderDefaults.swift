import Foundation
import CryptoKit

/// Preferences follow the same identity as the data stores. An explicit data
/// root (including the test/preview environment override) must never read or
/// write the user's normal application preferences.
enum ReaderDefaults {
    static let frameKey = "QingyueMainWindowFrame"
    static let navigationVisibleKey = "pageNavigationVisible"
    static let navigationVisibilityDidChange = Notification.Name("QingyuePageNavigationVisibilityDidChange")

    static func navigationVisible(in defaults: UserDefaults) -> Bool {
        defaults.object(forKey: navigationVisibleKey) as? Bool ?? true
    }

    static func setNavigationVisible(_ visible: Bool, in defaults: UserDefaults) {
        guard navigationVisible(in: defaults) != visible else { return }
        defaults.set(visible, forKey: navigationVisibleKey)
        // Observers reread their own defaults rather than using the sender's
        // value. Different test/data scopes must never share visibility state.
        NotificationCenter.default.post(name: navigationVisibilityDidChange, object: nil)
    }

    static func resolvedSupportDirectory(_ directory: URL? = nil) -> URL? {
        let selected = directory ?? ProcessInfo.processInfo.environment["QINGYUE_SUPPORT_DIRECTORY"]
            .flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
        return selected?.resolvingSymlinksInPath().standardizedFileURL
    }

    static func suiteName(for directory: URL) -> String {
        let path = directory.resolvingSymlinksInPath().standardizedFileURL.path
        let digest = SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
        return "local.xiaoyu.LightReader.scope." + digest
    }

    static func make(supportDirectory: URL? = nil) -> UserDefaults {
        guard let directory = resolvedSupportDirectory(supportDirectory) else { return .standard }
        // Suite creation only fails for an invalid name; our generated domain
        // is ASCII and deterministic. Never fall back to the user's domain.
        guard let defaults = UserDefaults(suiteName: suiteName(for: directory)) else {
            preconditionFailure("Unable to create an isolated preferences domain")
        }
        // Existing command-line tests provide defaults in NSArgumentDomain.
        // Treat these as registration fallbacks, so writes within this scope
        // remain observable. Do not copy any persistent user preferences.
        let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        defaults.setVolatileDomain([:], forName: UserDefaults.argumentDomain)
        defaults.register(defaults: arguments)
        return defaults
    }

    static func removeIsolatedDomain(for directory: URL) {
        let name = suiteName(for: directory)
        UserDefaults(suiteName: name)?.removePersistentDomain(forName: name)
    }
}

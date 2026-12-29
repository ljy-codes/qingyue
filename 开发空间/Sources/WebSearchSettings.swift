import Foundation

struct WebSearchEngine: Codable, Equatable {
    var id: String
    var name: String
    var urlTemplate: String
    var enabled: Bool
    var isBuiltIn: Bool

    static let builtInDefaults: [WebSearchEngine] = [
        WebSearchEngine(id: "google", name: "谷歌", urlTemplate: "https://www.google.com/search?q={query}", enabled: true, isBuiltIn: true),
        WebSearchEngine(id: "wikipedia", name: "维基百科", urlTemplate: "https://zh.wikipedia.org/w/index.php?search={query}", enabled: true, isBuiltIn: true),
        WebSearchEngine(id: "baidu", name: "百度", urlTemplate: "https://www.baidu.com/s?wd={query}", enabled: true, isBuiltIn: true),
        WebSearchEngine(id: "quark", name: "夸克", urlTemplate: "https://quark.sm.cn/s?q={query}", enabled: true, isBuiltIn: true)
    ]

    /// True if the template accepts a `{query}` / `%s` placeholder; otherwise
    /// the query is copied to the clipboard before opening the destination URL
    /// (convenient for AI chat portals that do not accept query parameters).
    var supportsQueryPlaceholder: Bool {
        urlTemplate.contains("{query}") || urlTemplate.contains("%s")
    }

    static func normalizedQuery(_ raw: String, maxLength: Int = 240) -> String {
        let collapsed = raw
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard collapsed.count > maxLength else { return collapsed }
        return String(collapsed.prefix(maxLength))
    }

    static func isValidTemplate(_ rawTemplate: String) -> Bool {
        let trimmed = rawTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let probe = trimmed
            .replacingOccurrences(of: "{query}", with: "test")
            .replacingOccurrences(of: "%s", with: "test")
        guard let url = URL(string: probe),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else {
            return false
        }
        return true
    }

    func buildSearchURL(for rawQuery: String) -> (url: URL, copiedQueryForClipboard: String?)? {
        guard !rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let trimmed = urlTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidTemplate(trimmed) else { return nil }

        if supportsQueryPlaceholder {
            let query = Self.normalizedQuery(rawQuery)
            guard !query.isEmpty else { return nil }
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "&+=?#/")
            guard let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
            let resolved = trimmed
                .replacingOccurrences(of: "{query}", with: encoded)
                .replacingOccurrences(of: "%s", with: encoded)
            guard let url = URL(string: resolved),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "https" || scheme == "http" else { return nil }
            return (url, nil)
        } else {
            guard let url = URL(string: trimmed),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "https" || scheme == "http" else { return nil }
            // Preserve original multi-line structure, indentation, and full length
            // when copying to clipboard for AI portals without query placeholders.
            return (url, rawQuery)
        }
    }
}

struct WebSearchConfig: Codable, Equatable {
    var engines: [WebSearchEngine]
    var defaultEngineID: String

    static var defaults: WebSearchConfig {
        WebSearchConfig(engines: WebSearchEngine.builtInDefaults, defaultEngineID: "google")
    }

    var enabledEngines: [WebSearchEngine] {
        let active = engines.filter { $0.enabled && WebSearchEngine.isValidTemplate($0.urlTemplate) }
        return active.isEmpty ? WebSearchEngine.builtInDefaults : active
    }

    var defaultEngine: WebSearchEngine {
        if let matched = enabledEngines.first(where: { $0.id == defaultEngineID }) {
            return matched
        }
        return enabledEngines.first ?? WebSearchEngine.builtInDefaults[0]
    }

    func normalized() -> WebSearchConfig {
        var cleaned: [WebSearchEngine] = []
        var seen = Set<String>()
        for engine in engines {
            let name = engine.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let template = engine.urlTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !engine.id.isEmpty, !name.isEmpty, WebSearchEngine.isValidTemplate(template),
                  seen.insert(engine.id).inserted else { continue }
            var copy = engine
            copy.name = name
            copy.urlTemplate = template
            cleaned.append(copy)
        }
        if cleaned.isEmpty { cleaned = WebSearchEngine.builtInDefaults }
        if !cleaned.contains(where: { $0.enabled }) {
            cleaned[0].enabled = true
        }
        let resolvedDefault = cleaned.first(where: { $0.id == defaultEngineID && $0.enabled })?.id
            ?? cleaned.first(where: { $0.enabled })?.id
            ?? cleaned[0].id
        return WebSearchConfig(engines: cleaned, defaultEngineID: resolvedDefault)
    }
}

enum WebSearchSettings {
    static let storageKey = "webSearchConfig"

    static func load(from defaults: UserDefaults) -> WebSearchConfig {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(WebSearchConfig.self, from: data) else {
            return .defaults
        }
        return decoded.normalized()
    }

    static func save(_ config: WebSearchConfig, to defaults: UserDefaults) {
        let normalized = config.normalized()
        if let data = try? JSONEncoder().encode(normalized) {
            defaults.set(data, forKey: storageKey)
        }
    }
}

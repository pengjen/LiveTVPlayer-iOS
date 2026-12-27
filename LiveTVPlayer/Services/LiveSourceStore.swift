import Foundation

@MainActor
final class LiveSourceStore: ObservableObject {
    static let defaultSourceURL = "https://raw.githubusercontent.com/pengjen/mytv/refs/heads/main/tv.txt"

    @Published var sources: [LiveSource] = []
    @Published var activeSourceId: String = ""
    @Published var autoHideSeconds: Int = 5

    private let defaults = UserDefaults.standard
    private let keySources = "live_tv_sources"
    private let keyActiveId = "live_tv_active_source_id"
    private let keyAutoHide = "live_tv_auto_hide_seconds"

    init() {
        load()
    }

    var activeSource: LiveSource {
        sources.first(where: { $0.id == activeSourceId }) ?? sources.first!
    }

    func load() {
        autoHideSeconds = defaults.integer(forKey: keyAutoHide)
        if autoHideSeconds < 3 || autoHideSeconds > 15 { autoHideSeconds = 5 }

        if let data = defaults.data(forKey: keySources),
           let decoded = try? JSONDecoder().decode([LiveSource].self, from: data),
           !decoded.isEmpty {
            sources = decoded
        } else {
            let def = LiveSource(
                id: "default_mytv_source",
                name: "預設直播源 (mytv)",
                url: Self.defaultSourceURL,
                isDefault: true
            )
            sources = [def]
            saveSources()
        }

        activeSourceId = defaults.string(forKey: keyActiveId) ?? sources.first!.id
        if !sources.contains(where: { $0.id == activeSourceId }) {
            activeSourceId = sources.first!.id
        }
    }

    func selectSource(_ source: LiveSource) {
        activeSourceId = source.id
        defaults.set(source.id, forKey: keyActiveId)
    }

    func addSource(name: String, url: String, customContent: String? = nil) -> LiveSource {
        let src = LiveSource(
            id: UUID().uuidString,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "自訂直播源" : name.trimmingCharacters(in: .whitespacesAndNewlines),
            url: url.trimmingCharacters(in: .whitespacesAndNewlines),
            customContent: customContent?.trimmingCharacters(in: .whitespacesAndNewlines),
            isDefault: false
        )
        sources.append(src)
        saveSources()
        selectSource(src)
        return src
    }

    @discardableResult
    func importSources(_ newSources: [LiveSource]) -> Int {
        var added = 0
        for src in newSources {
            let dup = sources.contains { (!src.url.isEmpty && $0.url == src.url) || $0.id == src.id }
            if !dup {
                sources.append(src)
                added += 1
            }
        }
        if added > 0 { saveSources() }
        return added
    }

    func deleteSource(_ source: LiveSource) {
        guard sources.count > 1 else { return }
        sources.removeAll { $0.id == source.id }
        saveSources()
        if activeSourceId == source.id, let first = sources.first {
            selectSource(first)
        }
    }

    func resetToDefault() {
        let def = LiveSource(
            id: "default_mytv_source",
            name: "預設直播源 (mytv)",
            url: Self.defaultSourceURL,
            isDefault: true
        )
        sources = [def]
        saveSources()
        selectSource(def)
    }

    func setAutoHideSeconds(_ seconds: Int) {
        autoHideSeconds = max(3, min(15, seconds))
        defaults.set(autoHideSeconds, forKey: keyAutoHide)
    }

    func saveLastChannel(sourceId: String, category: String, channel: String) {
        defaults.set(category, forKey: "last_cat_\(sourceId)")
        defaults.set(channel, forKey: "last_chan_\(sourceId)")
    }

    func getLastChannel(sourceId: String) -> (String?, String?) {
        (defaults.string(forKey: "last_cat_\(sourceId)"), defaults.string(forKey: "last_chan_\(sourceId)"))
    }

    func fetchCategories(for source: LiveSource) async throws -> [ChannelCategory] {
        if source.isLocalContent {
            let parsed = PlaylistParser.parse(source.customContent ?? "")
            if parsed.isEmpty {
                throw NSError(domain: "Playlist", code: -1, userInfo: [NSLocalizedDescriptionKey: "無法解析直播源內容"])
            }
            return parsed
        }
        guard let url = URL(string: source.url) else {
            throw NSError(domain: "Playlist", code: -1, userInfo: [NSLocalizedDescriptionKey: "無效的直播源網址"])
        }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue("Mozilla/5.0 (iPad; CPU OS 17_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii) ?? ""
        let parsed = PlaylistParser.parse(text)
        if parsed.isEmpty {
            throw NSError(domain: "Playlist", code: -1, userInfo: [NSLocalizedDescriptionKey: "直播源內容為空或格式不支援"])
        }
        return parsed
    }

    private func saveSources() {
        if let data = try? JSONEncoder().encode(sources) {
            defaults.set(data, forKey: keySources)
        }
    }
}

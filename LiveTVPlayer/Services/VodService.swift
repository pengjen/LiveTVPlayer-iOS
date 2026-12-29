import Foundation

@MainActor
final class VodService: ObservableObject {
    @Published var repos: [TvBoxRepo] = []
    @Published var activeRepoId: String = ""
    @Published var customSites: [TvBoxSite] = []
    @Published var history: [WatchHistoryItem] = []
    @Published var favorites: [VodItem] = []

    private let defaults = UserDefaults.standard
    private let keyRepos = "tvbox_ios_repos"
    private let keyActiveRepo = "tvbox_ios_active_repo"
    private let keyCustomSites = "tvbox_ios_custom_sites"
    private let keyHistory = "tvbox_ios_history"
    private let keyFavorites = "tvbox_ios_favorites"
    private let keyLastSiteKey = "tvbox_ios_last_site"

    init() {
        loadAll()
    }

    private func loadAll() {
        if let d = defaults.data(forKey: keyRepos), let r = try? JSONDecoder().decode([TvBoxRepo].self, from: d) {
            repos = r
        }
        activeRepoId = defaults.string(forKey: keyActiveRepo) ?? ""
        if let d = defaults.data(forKey: keyCustomSites), let s = try? JSONDecoder().decode([TvBoxSite].self, from: d) {
            customSites = s
        }
        if let d = defaults.data(forKey: keyHistory), let h = try? JSONDecoder().decode([WatchHistoryItem].self, from: d) {
            history = h
        }
        if let d = defaults.data(forKey: keyFavorites), let f = try? JSONDecoder().decode([VodItem].self, from: d) {
            favorites = f
        }
    }

    func addRepo(name: String, url: String) -> TvBoxRepo {
        let trimmedUrl = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = repos.first(where: { $0.url == trimmedUrl }) {
            setActiveRepo(existing.id)
            return existing
        }
        let repo = TvBoxRepo(
            id: UUID().uuidString,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "影視倉" : name.trimmingCharacters(in: .whitespacesAndNewlines),
            url: trimmedUrl
        )
        repos.append(repo)
        saveRepos()
        setActiveRepo(repo.id)
        return repo
    }

    func deleteRepo(_ id: String) {
        repos.removeAll { $0.id == id }
        saveRepos()
        if activeRepoId == id {
            setActiveRepo(repos.first?.id ?? "")
        }
    }

    func setActiveRepo(_ id: String) {
        activeRepoId = id
        defaults.set(id, forKey: keyActiveRepo)
    }

    func addCustomSite(name: String, api: String) -> TvBoxSite {
        let site = TvBoxSite(
            key: "custom_\(UUID().uuidString)",
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "自訂站點" : name.trimmingCharacters(in: .whitespacesAndNewlines),
            type: 1,
            api: api.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        customSites.insert(site, at: 0)
        if let d = try? JSONEncoder().encode(customSites) {
            defaults.set(d, forKey: keyCustomSites)
        }
        return site
    }

    func saveLastSiteKey(_ key: String) { defaults.set(key, forKey: keyLastSiteKey) }
    func getLastSiteKey() -> String { defaults.string(forKey: keyLastSiteKey) ?? "" }

    private func saveRepos() {
        if let d = try? JSONEncoder().encode(repos) { defaults.set(d, forKey: keyRepos) }
    }

    // MARK: - History & Favorites

    func saveHistory(_ item: WatchHistoryItem) {
        history.removeAll { $0.vodId == item.vodId && $0.siteApi == item.siteApi }
        history.insert(item, at: 0)
        if history.count > 50 { history = Array(history.prefix(50)) }
        if let d = try? JSONEncoder().encode(history) { defaults.set(d, forKey: keyHistory) }
    }

    func getHistoryItem(vodId: String, siteApi: String) -> WatchHistoryItem? {
        history.first { $0.vodId == vodId && $0.siteApi == siteApi }
    }

    func deleteHistory(_ item: WatchHistoryItem) {
        history.removeAll { $0.id == item.id }
        if let d = try? JSONEncoder().encode(history) { defaults.set(d, forKey: keyHistory) }
    }

    func clearHistory() {
        history.removeAll()
        defaults.removeObject(forKey: keyHistory)
    }

    func isFavorite(vodId: String, siteApi: String) -> Bool {
        favorites.contains { $0.vodId == vodId && $0.siteApi == siteApi }
    }

    @discardableResult
    func toggleFavorite(_ item: VodItem) -> Bool {
        if let idx = favorites.firstIndex(where: { $0.vodId == item.vodId && $0.siteApi == item.siteApi }) {
            favorites.remove(at: idx)
            if let d = try? JSONEncoder().encode(favorites) { defaults.set(d, forKey: keyFavorites) }
            return false
        } else {
            favorites.insert(item, at: 0)
            if favorites.count > 100 { favorites = Array(favorites.prefix(100)) }
            if let d = try? JSONEncoder().encode(favorites) { defaults.set(d, forKey: keyFavorites) }
            return true
        }
    }

    func removeFavorite(_ item: VodItem) {
        favorites.removeAll { $0.id == item.id }
        if let d = try? JSONEncoder().encode(favorites) { defaults.set(d, forKey: keyFavorites) }
    }

    func clearFavorites() {
        favorites.removeAll()
        defaults.removeObject(forKey: keyFavorites)
    }

    // MARK: - Networking & CMS API

    func fetchTvBoxConfig(url: String) async throws -> TvBoxConfig {
        let text = try await httpGet(url)
        return try TvBoxConfigParser.parse(text, baseUrl: url)
    }

    func fetchCategoriesAndHome(site: TvBoxSite) async throws -> ([VodCategory], [VodItem]) {
        let listText = try await httpGet(buildApiUrl(site.api, ["ac": "list"]))
        let categories = parseCategories(listText)
        let videoText = try await httpGet(buildApiUrl(site.api, ["ac": "videolist", "pg": "1"]))
        let videos = parseVideos(videoText, site: site)
        return (categories, videos)
    }

    func fetchCategoryVideos(site: TvBoxSite, typeId: String, page: Int) async throws -> [VodItem] {
        var params = ["ac": "videolist", "pg": "\(page)"]
        if !typeId.isEmpty && typeId != "all" {
            params["t"] = typeId
        }
        let text = try await httpGet(buildApiUrl(site.api, params))
        return parseVideos(text, site: site)
    }

    func searchVideos(site: TvBoxSite, keyword: String, page: Int = 1) async throws -> [VodItem] {
        let simplified = ChineseConverter.toSimplified(keyword).trimmingCharacters(in: .whitespacesAndNewlines)
        let queries = (!simplified.isEmpty && simplified != keyword) ? [simplified, keyword] : [keyword]

        var merged: [VodItem] = []
        var seen = Set<String>()
        for q in queries {
            if let text = try? await httpGet(buildApiUrl(site.api, ["ac": "videolist", "wd": q, "pg": "\(page)"])) {
                for item in parseVideos(text, site: site) where !seen.contains(item.id) {
                    seen.insert(item.id)
                    merged.append(item)
                }
            }
        }
        return merged
    }

    func fetchVideoDetail(siteApi: String, siteKey: String, siteType: Int, vodId: String) async throws -> VodItem {
        let site = TvBoxSite(key: siteKey, name: siteKey, type: siteType, api: siteApi)
        let text = try await httpGet(buildApiUrl(siteApi, ["ac": "detail", "ids": vodId]))
        guard let first = parseVideos(text, site: site).first else {
            throw NSError(domain: "VodService", code: -1, userInfo: [NSLocalizedDescriptionKey: "找不到影片詳情"])
        }
        return first
    }

    private func httpGet(_ urlStr: String) async throws -> String {
        guard let url = URL(string: urlStr) else {
            throw NSError(domain: "VodService", code: -1, userInfo: [NSLocalizedDescriptionKey: "無效網址"])
        }
        var req = URLRequest(url: url, timeoutInterval: 18)
        req.setValue("okhttp/3.15", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let httpResp = resp as? HTTPURLResponse, !(200...299).contains(httpResp.statusCode) {
            throw NSError(domain: "VodService", code: httpResp.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(httpResp.statusCode)"])
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func buildApiUrl(_ base: String, _ params: [String: String]) -> String {
        guard var comps = URLComponents(string: base) else { return base }
        var items = comps.queryItems ?? []
        for (k, v) in params {
            items.removeAll { $0.name == k }
            items.append(URLQueryItem(name: k, value: v))
        }
        comps.queryItems = items
        return comps.string ?? base
    }

    private func parseCategories(_ raw: String) -> [VodCategory] {
        var result = [VodCategory(typeId: "all", typeName: "最新推薦")]
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = trimmed.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root["class"] as? [[String: Any]] else {
            return result
        }
        for obj in arr {
            let id = "\(obj["type_id"] ?? "")"
            let name = ChineseConverter.toTraditional("\(obj["type_name"] ?? "")")
            if !id.isEmpty && !name.isEmpty {
                result.append(VodCategory(typeId: id, typeName: name))
            }
        }
        return result
    }

    private func parseVideos(_ raw: String, site: TvBoxSite) -> [VodItem] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = trimmed.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root["list"] as? [[String: Any]] else {
            return []
        }

        return arr.compactMap { obj in
            let vodId = "\(obj["vod_id"] ?? obj["id"] ?? "")"
            let rawName = "\(obj["vod_name"] ?? obj["name"] ?? "")"
            let name = ChineseConverter.toTraditional(rawName)
            guard !vodId.isEmpty, !name.isEmpty else { return nil }

            let groups = parsePlayGroups(
                from: "\(obj["vod_play_from"] ?? "")",
                urls: "\(obj["vod_play_url"] ?? "")"
            )

            return VodItem(
                vodId: vodId,
                siteKey: site.key,
                siteApi: site.api,
                siteType: site.type,
                name: name,
                pic: "\(obj["vod_pic"] ?? "")",
                remarks: ChineseConverter.toTraditional("\(obj["vod_remarks"] ?? "")"),
                year: "\(obj["vod_year"] ?? "")",
                area: ChineseConverter.toTraditional("\(obj["vod_area"] ?? "")"),
                typeName: ChineseConverter.toTraditional("\(obj["type_name"] ?? "")"),
                actor: ChineseConverter.toTraditional("\(obj["vod_actor"] ?? "")"),
                director: ChineseConverter.toTraditional("\(obj["vod_director"] ?? "")"),
                content: ChineseConverter.toTraditional(stripHtml("\(obj["vod_content"] ?? "")")),
                playGroups: groups
            )
        }
    }

    private func parsePlayGroups(from playFromRaw: String, urls playUrlRaw: String) -> [VodPlayGroup] {
        guard !playUrlRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        let fromParts = playFromRaw.components(separatedBy: "$$$")
        let urlGroups = playUrlRaw.components(separatedBy: "$$$")
        var result: [VodPlayGroup] = []

        for (idx, groupStr) in urlGroups.enumerated() {
            let fromRaw = idx < fromParts.count ? fromParts[idx].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let fromName = fromRaw.isEmpty ? "線路 \(idx + 1)" : ChineseConverter.toTraditional(fromRaw)
            let episodes = groupStr.components(separatedBy: "#").enumerated().compactMap { epIdx, epRaw -> VodEpisode? in
                let trimmed = epRaw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                if let dollarIdx = trimmed.firstIndex(of: "$") {
                    let epName = ChineseConverter.toTraditional(String(trimmed[..<dollarIdx]).trimmingCharacters(in: .whitespacesAndNewlines))
                    let epUrl = String(trimmed[trimmed.index(after: dollarIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    return epUrl.isEmpty ? nil : VodEpisode(name: epName.isEmpty ? "第\(epIdx + 1)集" : epName, url: epUrl)
                } else {
                    return VodEpisode(name: "第\(epIdx + 1)集", url: trimmed)
                }
            }
            if !episodes.isEmpty {
                result.append(VodPlayGroup(from: fromName, episodes: episodes))
            }
        }
        return result
    }

    private func stripHtml(_ html: String) -> String {
        html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

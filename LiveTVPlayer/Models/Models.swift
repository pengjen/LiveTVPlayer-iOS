import Foundation

struct LiveSource: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var url: String
    var customContent: String?
    var isDefault: Bool = false

    var isLocalContent: Bool {
        !(customContent ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && url.isEmpty
    }
}

struct Channel: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let category: String
    let urls: [String]
}

struct ChannelCategory: Identifiable {
    let id = UUID()
    let name: String
    let channels: [Channel]
}

struct TvBoxRepo: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var url: String
}

struct TvBoxSite: Identifiable, Codable, Equatable {
    var id: String { "\(key)|\(api)" }
    var key: String
    var name: String
    var type: Int
    var api: String
    var searchable: Bool = true
    var ext: String = ""

    var isStandardCms: Bool {
        (type == 0 || type == 1 || type == 4) &&
        (api.lowercased().hasPrefix("http://") || api.lowercased().hasPrefix("https://"))
    }
}

struct TvBoxConfig {
    var isMultiRepo: Bool = false
    var subRepos: [TvBoxRepo] = []
    var lives: [LiveSource] = []
    var sites: [TvBoxSite] = []
}

struct VodCategory: Identifiable, Equatable {
    var id: String { typeId }
    let typeId: String
    let typeName: String
}

struct VodEpisode: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let url: String
}

struct VodPlayGroup: Identifiable, Equatable {
    let id = UUID()
    let from: String
    let episodes: [VodEpisode]
}

struct VodItem: Identifiable, Codable, Equatable {
    var id: String { "\(siteKey)|\(vodId)" }
    let vodId: String
    let siteKey: String
    let siteApi: String
    let siteType: Int
    var name: String
    var pic: String
    var remarks: String
    var year: String = ""
    var area: String = ""
    var typeName: String = ""
    var actor: String = ""
    var director: String = ""
    var content: String = ""
    var playGroups: [VodPlayGroup] = []

    enum CodingKeys: String, CodingKey {
        case vodId, siteKey, siteApi, siteType, name, pic, remarks, year, area, typeName, actor, director, content
    }
}

struct WatchHistoryItem: Identifiable, Codable, Equatable {
    var id: String { "\(siteApi)|\(vodId)" }
    let vodId: String
    let siteKey: String
    let siteApi: String
    let siteType: Int
    let name: String
    let pic: String
    let remarks: String
    let lastEpisodeName: String
    let lastPlayGroupIndex: Int
    let lastEpisodeIndex: Int
    var lastPositionSeconds: Double = 0
    let updatedAt: TimeInterval
}

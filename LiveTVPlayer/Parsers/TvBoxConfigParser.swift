import Foundation

enum TvBoxConfigParser {
    static func parse(_ rawText: String, baseUrl: String = "") throws -> TvBoxConfig {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{FEFF}", with: "")
        let decoded = decodeIfNeeded(trimmed)
        let cleaned = stripCommentsAndTrailingCommas(decoded)

        guard let data = cleaned.data(using: .utf8),
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "TvBoxConfig", code: -1, userInfo: [NSLocalizedDescriptionKey: "無法解析 TVBox JSON 配置"])
        }

        if let storeHouse = root["storeHouse"] as? [[String: Any]], !storeHouse.isEmpty {
            let subRepos = storeHouse.enumerated().compactMap { idx, obj -> TvBoxRepo? in
                let url = resolveUrl(baseUrl, (obj["sourceUrl"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
                let name = (obj["sourceName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !url.isEmpty else { return nil }
                return TvBoxRepo(id: "sub_\(url.hashValue)", name: name.isEmpty ? "倉 \(idx + 1)" : name, url: url)
            }
            if !subRepos.isEmpty {
                return TvBoxConfig(isMultiRepo: true, subRepos: subRepos)
            }
        }

        if let urls = root["urls"] as? [[String: Any]], !urls.isEmpty {
            let subRepos = urls.enumerated().compactMap { idx, obj -> TvBoxRepo? in
                let url = resolveUrl(baseUrl, (obj["url"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
                let name = (obj["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !url.isEmpty else { return nil }
                return TvBoxRepo(id: "sub_\(url.hashValue)", name: name.isEmpty ? "路線 \(idx + 1)" : name, url: url)
            }
            if !subRepos.isEmpty {
                return TvBoxConfig(isMultiRepo: true, subRepos: subRepos)
            }
        }

        var lives: [LiveSource] = []
        if let livesArr = root["lives"] as? [[String: Any]] {
            for (idx, obj) in livesArr.enumerated() {
                let url = resolveUrl(baseUrl, (obj["url"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
                let name = (obj["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let finalName = name.isEmpty ? "倉內直播源 \(idx + 1)" : name
                if url.lowercased().hasPrefix("http://") || url.lowercased().hasPrefix("https://") {
                    lives.append(LiveSource(id: "tvbox_live_\(url.hashValue)", name: finalName, url: url))
                }
            }
        }

        var sites: [TvBoxSite] = []
        if let sitesArr = root["sites"] as? [[String: Any]] {
            for (idx, obj) in sitesArr.enumerated() {
                let key = ((obj["key"] as? String) ?? "site_\(idx)").trimmingCharacters(in: .whitespacesAndNewlines)
                let name = ((obj["name"] as? String) ?? key).trimmingCharacters(in: .whitespacesAndNewlines)
                let type = (obj["type"] as? Int) ?? 1
                let api = resolveUrl(baseUrl, (obj["api"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
                let searchable = ((obj["searchable"] as? Int) ?? 1) != 0
                if !api.isEmpty {
                    sites.append(TvBoxSite(key: key, name: name, type: type, api: api, searchable: searchable))
                }
            }
        }

        return TvBoxConfig(isMultiRepo: false, lives: lives, sites: sites)
    }

    private static func decodeIfNeeded(_ input: String) -> String {
        if input.hasPrefix("{") || input.hasPrefix("[") { return input }
        if let range = input.range(of: "**") {
            let b64 = String(input[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if let data = Data(base64Encoded: b64, options: .ignoreUnknownCharacters),
               let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               str.hasPrefix("{") || str.hasPrefix("[") {
                return str
            }
        }
        return input
    }

    private static func resolveUrl(_ baseUrl: String, _ target: String) -> String {
        if target.isEmpty { return "" }
        if target.lowercased().hasPrefix("http://") || target.lowercased().hasPrefix("https://") {
            return target
        }
        if target.hasPrefix("./"), let slashIdx = baseUrl.lastIndex(of: "/") {
            let prefix = String(baseUrl[..<slashIdx])
            return "\(prefix)/\(String(target.dropFirst(2)))"
        }
        return target
    }

    private static func stripCommentsAndTrailingCommas(_ input: String) -> String {
        var result = ""
        let chars = Array(input)
        var inString = false
        var escaped = false
        var i = 0

        while i < chars.count {
            let c = chars[i]
            let next: Character = (i + 1 < chars.count) ? chars[i + 1] : "\0"
            if inString {
                result.append(c)
                if escaped {
                    escaped = false
                } else if c == "\\" {
                    escaped = true
                } else if c == "\"" {
                    inString = false
                }
                i += 1
            } else {
                if c == "\"" {
                    inString = true
                    result.append(c)
                    i += 1
                } else if c == "/" && next == "/" {
                    i += 2
                    while i < chars.count && chars[i] != "\n" && chars[i] != "\r" { i += 1 }
                } else if c == "/" && next == "*" {
                    i += 2
                    while i + 1 < chars.count && !(chars[i] == "*" && chars[i + 1] == "/") { i += 1 }
                    i += 2
                } else {
                    result.append(c)
                    i += 1
                }
            }
        }

        if let regex = try? NSRegularExpression(pattern: #",\s*([}\]])"#) {
            let ns = result as NSString
            result = regex.stringByReplacingMatches(in: result, range: NSRange(location: 0, length: ns.length), withTemplate: "$1")
        }
        return result
    }
}

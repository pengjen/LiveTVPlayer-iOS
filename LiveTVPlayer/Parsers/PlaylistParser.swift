import Foundation

enum PlaylistParser {
    private static let streamSchemes = ["http://", "https://", "rtsp://", "rtmp://", "udp://", "rtp://", "mms://"]

    static func parse(_ rawContent: String) -> [ChannelCategory] {
        let content = rawContent
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{FEFF}", with: "")
        guard !content.isEmpty else { return [] }

        if content.hasPrefix("{") || content.hasPrefix("[") {
            let jsonResult = parseJson(content)
            if !jsonResult.isEmpty { return jsonResult }
        }

        if content.range(of: "#EXTM3U", options: .caseInsensitive) != nil ||
           content.range(of: "#EXTINF:", options: .caseInsensitive) != nil {
            return parseM3u(content)
        }

        return parseTxt(content)
    }

    private static func parseTxt(_ content: String) -> [ChannelCategory] {
        var categoryOrder: [String] = []
        var categoryMap: [String: (order: [String], channels: [String: [String]])] = [:]
        var currentCategory = "預設分類"

        for rawLine in content.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("//") { continue }

            let compact = line.replacingOccurrences(of: " ", with: "")
            if compact.lowercased().hasSuffix(",#genre#") {
                let catName = line.components(separatedBy: ",").dropLast().joined(separator: ",")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                currentCategory = catName.isEmpty ? "預設分類" : catName
                if categoryMap[currentCategory] == nil {
                    categoryOrder.append(currentCategory)
                    categoryMap[currentCategory] = ([], [:])
                }
                continue
            }

            let name: String
            let urlPart: String
            if let commaIdx = line.firstIndex(of: ",") {
                name = String(line[..<commaIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
                urlPart = String(line[line.index(after: commaIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                let parts = line.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
                if parts.count == 2 && isStreamUrl(String(parts[1])) {
                    name = String(parts[0]).trimmingCharacters(in: .whitespacesAndNewlines)
                    urlPart = String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    continue
                }
            }

            guard !name.isEmpty, !urlPart.isEmpty else { continue }
            let urls = splitBackupUrls(urlPart)
            guard !urls.isEmpty else { continue }
            addChannel(&categoryOrder, &categoryMap, category: currentCategory, name: name, urls: urls)
        }

        return buildCategories(categoryOrder, categoryMap)
    }

    private static func parseM3u(_ content: String) -> [ChannelCategory] {
        var categoryOrder: [String] = []
        var categoryMap: [String: (order: [String], channels: [String: [String]])] = [:]
        var pendingName: String?
        var pendingCategory = "預設分類"

        for rawLine in content.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }

            if line.uppercased().hasPrefix("#EXTM3U") {
                continue
            } else if line.uppercased().hasPrefix("#EXTINF:") {
                if let grp = extractGroupTitle(from: line), !grp.isEmpty {
                    pendingCategory = grp
                }
                if let commaIdx = line.lastIndex(of: ",") {
                    let after = String(line[line.index(after: commaIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    pendingName = after.isEmpty ? "未命名頻道" : after
                } else {
                    pendingName = "未命名頻道"
                }
            } else if line.uppercased().hasPrefix("#EXTGRP:") {
                let grp = String(line.dropFirst(8)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !grp.isEmpty { pendingCategory = grp }
            } else if line.hasPrefix("#") {
                continue
            } else {
                let urls = splitBackupUrls(line)
                if !urls.isEmpty {
                    let name = (pendingName?.isEmpty == false) ? pendingName! : "頻道"
                    addChannel(&categoryOrder, &categoryMap, category: pendingCategory, name: name, urls: urls)
                }
                pendingName = nil
                pendingCategory = "預設分類"
            }
        }

        return buildCategories(categoryOrder, categoryMap)
    }

    private static func extractGroupTitle(from line: String) -> String? {
        if let regex = try? NSRegularExpression(pattern: #"group-title\s*=\s*"([^"]*)""#, options: .caseInsensitive),
           let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
           let range = Range(match.range(at: 1), in: line) {
            return String(line[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    private static func parseJson(_ content: String) -> [ChannelCategory] {
        guard let data = content.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) else {
            return []
        }

        var categoryOrder: [String] = []
        var categoryMap: [String: (order: [String], channels: [String: [String]])] = [:]

        func processArray(_ arr: [[String: Any]], defaultCategory: String) {
            for item in arr {
                if let nested = item["channels"] as? [[String: Any]] {
                    let grp = (item["group"] as? String) ?? (item["category"] as? String) ?? (item["name"] as? String) ?? defaultCategory
                    processArray(nested, defaultCategory: grp)
                    continue
                }
                let name = ((item["name"] as? String) ?? (item["title"] as? String) ?? (item["channel"] as? String) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }
                let cat = ((item["group"] as? String) ?? (item["category"] as? String) ?? (item["groupTitle"] as? String) ?? defaultCategory)
                    .trimmingCharacters(in: .whitespacesAndNewlines)

                var urls: [String] = []
                if let single = (item["url"] as? String) ?? (item["src"] as? String) ?? (item["stream"] as? String) {
                    urls.append(contentsOf: splitBackupUrls(single))
                }
                if let multi = item["urls"] as? [String] {
                    multi.forEach { urls.append(contentsOf: splitBackupUrls($0)) }
                }
                if !urls.isEmpty {
                    addChannel(&categoryOrder, &categoryMap, category: cat, name: name, urls: urls)
                }
            }
        }

        if let arr = obj as? [[String: Any]] {
            processArray(arr, defaultCategory: "預設分類")
        } else if let dict = obj as? [String: Any] {
            let keys = ["channels", "lives", "data", "list", "items"]
            var handled = false
            for k in keys {
                if let arr = dict[k] as? [[String: Any]] {
                    processArray(arr, defaultCategory: "預設分類")
                    handled = true
                    break
                }
            }
            if !handled {
                for (k, v) in dict {
                    if let arr = v as? [[String: Any]] {
                        processArray(arr, defaultCategory: k)
                    }
                }
            }
        }

        return buildCategories(categoryOrder, categoryMap)
    }

    private static func splitBackupUrls(_ urlPart: String) -> [String] {
        urlPart.components(separatedBy: "#")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && isStreamUrl($0) }
    }

    private static func isStreamUrl(_ url: String) -> Bool {
        let lower = url.lowercased()
        return streamSchemes.contains { lower.hasPrefix($0) }
    }

    private static func addChannel(
        _ categoryOrder: inout [String],
        _ categoryMap: inout [String: (order: [String], channels: [String: [String]])],
        category: String,
        name: String,
        urls: [String]
    ) {
        let cat = category.isEmpty ? "預設分類" : category
        if categoryMap[cat] == nil {
            categoryOrder.append(cat)
            categoryMap[cat] = ([], [:])
        }
        if categoryMap[cat]!.channels[name] == nil {
            categoryMap[cat]!.order.append(name)
            categoryMap[cat]!.channels[name] = []
        }
        for u in urls where !categoryMap[cat]!.channels[name]!.contains(u) {
            categoryMap[cat]!.channels[name]!.append(u)
        }
    }

    private static func buildCategories(
        _ categoryOrder: [String],
        _ categoryMap: [String: (order: [String], channels: [String: [String]])]
    ) -> [ChannelCategory] {
        categoryOrder.compactMap { catName in
            guard let entry = categoryMap[catName], !entry.order.isEmpty else { return nil }
            let channels = entry.order.compactMap { chName -> Channel? in
                guard let urls = entry.channels[chName], !urls.isEmpty else { return nil }
                return Channel(name: chName, category: catName, urls: urls)
            }
            return channels.isEmpty ? nil : ChannelCategory(name: catName, channels: channels)
        }
    }
}

import Foundation

enum YouTubeResolver {
    static func isYouTubeUrl(_ url: String) -> Bool {
        let lower = url.lowercased()
        return lower.contains("youtube.com/") || lower.contains("youtu.be/") || lower.contains("youtube-nocookie.com/")
    }

    static func resolveLiveHlsUrl(_ rawUrl: String) async throws -> String {
        if !isYouTubeUrl(rawUrl) { return rawUrl }

        var videoId = extractVideoId(from: rawUrl)
        if videoId == nil {
            videoId = try await fetchVideoIdFromPage(rawUrl)
        }
        guard let vid = videoId else {
            throw NSError(domain: "YouTubeResolver", code: -1, userInfo: [NSLocalizedDescriptionKey: "無法從 YouTube 連結取得直播影片 ID"])
        }

        if let hls = try? await fetchInnertubeHls(videoId: vid), !hls.isEmpty {
            return hls
        }

        let watchHtml = try await httpGet(
            "https://www.youtube.com/watch?v=\(vid)",
            ua: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/124.0.0.0 Safari/537.36"
        )
        if let hls = firstMatch(pattern: #""hlsManifestUrl"\s*:\s*"([^"]+)""#, in: watchHtml)?
            .replacingOccurrences(of: "\\u0026", with: "&")
            .replacingOccurrences(of: "\\/", with: "/"),
           !hls.isEmpty {
            return hls
        }

        throw NSError(domain: "YouTubeResolver", code: -2, userInfo: [NSLocalizedDescriptionKey: "此 YouTube 影片目前非直播中或無法取得 HLS 串流"])
    }

    private static func extractVideoId(from url: String) -> String? {
        let clean = url.components(separatedBy: "#").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? url
        let patterns = [
            #"[?&]v=([a-zA-Z0-9_-]{11})"#,
            #"youtu\.be/([a-zA-Z0-9_-]{11})"#,
            #"youtube\.com/live/([a-zA-Z0-9_-]{11})"#,
            #"youtube(?:-nocookie)?\.com/embed/([a-zA-Z0-9_-]{11})"#
        ]
        for p in patterns {
            if let m = firstMatch(pattern: p, in: clean) { return m }
        }
        return nil
    }

    private static func fetchVideoIdFromPage(_ urlStr: String) async throws -> String? {
        let html = try await httpGet(
            urlStr,
            ua: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/124.0.0.0 Safari/537.36"
        )
        if let canonical = firstMatch(pattern: #"rel="canonical"\s+href="https://www\.youtube\.com/watch\?v=([a-zA-Z0-9_-]{11})""#, in: html) {
            return canonical
        }
        return firstMatch(pattern: #""videoId"\s*:\s*"([a-zA-Z0-9_-]{11})""#, in: html)
    }

    private static func fetchInnertubeHls(videoId: String) async throws -> String? {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else { return nil }
        let payload: [String: Any] = [
            "videoId": videoId,
            "context": [
                "client": [
                    "clientName": "IOS",
                    "clientVersion": "19.29.1",
                    "hl": "zh-TW",
                    "gl": "TW"
                ]
            ]
        ]
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("com.google.ios.youtube/19.29.1 (iPhone16,2; U; CPU iOS 17_5_1 like Mac OS X;)", forHTTPHeaderField: "User-Agent")
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) { return nil }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let streamingData = json["streamingData"] as? [String: Any],
              let hls = streamingData["hlsManifestUrl"] as? String else {
            return nil
        }
        return hls.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func httpGet(_ urlStr: String, ua: String) async throws -> String {
        guard let url = URL(string: urlStr) else { return "" }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue("zh-TW,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        let (data, _) = try await URLSession.shared.data(for: req)
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func firstMatch(pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[range])
    }
}

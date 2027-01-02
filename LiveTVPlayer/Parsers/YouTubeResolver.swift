import Foundation

enum YouTubeResolver {
    private struct InnertubeClient {
        let id: String
        let name: String
        let version: String
        let userAgent: String
    }

    private static let clients: [InnertubeClient] = [
        InnertubeClient(
            id: "5",
            name: "IOS",
            version: "20.10.4",
            userAgent: "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)"
        ),
        InnertubeClient(
            id: "28",
            name: "ANDROID_VR",
            version: "1.60.19",
            userAgent: "com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip"
        ),
        InnertubeClient(
            id: "3",
            name: "ANDROID",
            version: "20.10.38",
            userAgent: "com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip"
        ),
        InnertubeClient(
            id: "7",
            name: "TVHTML5",
            version: "7.20250101.00.00",
            userAgent: "Mozilla/5.0 (ChromiumStylePlatform) Cobalt/Version"
        )
    ]

    static func isYouTubeUrl(_ url: String) -> Bool {
        let lower = url.lowercased()
        return lower.contains("youtube.com/") || lower.contains("youtu.be/") || lower.contains("youtube-nocookie.com/")
    }

    static func resolveLiveHlsUrl(_ rawUrl: String) async throws -> String {
        if !isYouTubeUrl(rawUrl) { return rawUrl }

        var videoId = extractVideoId(from: rawUrl)
        var pageHtml = ""
        if videoId == nil {
            pageHtml = try await httpGet(
                rawUrl,
                ua: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36"
            )
            videoId = extractVideoIdFromHtml(pageHtml)
        }
        guard let vid = videoId else {
            throw NSError(domain: "YouTubeResolver", code: -1, userInfo: [NSLocalizedDescriptionKey: "無法從 YouTube 連結取得直播影片 ID"])
        }

        let watchHtml: String
        if pageHtml.contains("ytInitialPlayerResponse") {
            watchHtml = pageHtml
        } else {
            watchHtml = try await httpGet(
                "https://www.youtube.com/watch?v=\(vid)",
                ua: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36"
            )
        }

        if let embeddedHls = extractHlsFromHtml(watchHtml), !embeddedHls.isEmpty {
            return embeddedHls
        }

        let visitorData = firstMatch(pattern: #""visitorData"\s*:\s*"([^"]+)""#, in: watchHtml)
        var lastReason: String?

        for ic in clients {
            let (hls, reason) = (try? await fetchInnertubeHls(videoId: vid, client: ic, visitorData: visitorData)) ?? (nil, nil)
            if let hls = hls, !hls.isEmpty {
                return hls
            }
            if let reason = reason, !reason.isEmpty {
                lastReason = reason
            }
        }

        let msg = lastReason.map { "YouTube 無法播放：\($0)" } ?? "此 YouTube 影片目前非直播中或無法取得 HLS 串流"
        throw NSError(domain: "YouTubeResolver", code: -2, userInfo: [NSLocalizedDescriptionKey: msg])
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

    private static func extractVideoIdFromHtml(_ html: String) -> String? {
        if let canonical = firstMatch(pattern: #"rel="canonical"\s+href="https://www\.youtube\.com/watch\?v=([a-zA-Z0-9_-]{11})""#, in: html) {
            return canonical
        }
        return firstMatch(pattern: #""videoId"\s*:\s*"([a-zA-Z0-9_-]{11})""#, in: html)
    }

    private static func extractHlsFromHtml(_ html: String) -> String? {
        guard let raw = firstMatch(pattern: #"\\?"hlsManifestUrl\\?"\s*:\s*\\?"([^"\\]+)\\?""#, in: html) else {
            return nil
        }
        let cleaned = raw.replacingOccurrences(of: "\\u0026", with: "&")
            .replacingOccurrences(of: "\\/", with: "/")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.hasPrefix("http") ? cleaned : nil
    }

    private static func fetchInnertubeHls(videoId: String, client ic: InnertubeClient, visitorData: String?) async throws -> (String?, String?) {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else { return (nil, nil) }
        var clientDict: [String: Any] = [
            "clientName": ic.name,
            "clientVersion": ic.version,
            "hl": "zh-TW",
            "gl": "TW"
        ]
        if let vd = visitorData, !vd.isEmpty {
            clientDict["visitorData"] = vd
        }
        let payload: [String: Any] = [
            "videoId": videoId,
            "contentCheckOk": true,
            "racyCheckOk": true,
            "context": ["client": clientDict]
        ]
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(ic.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(ic.id, forHTTPHeaderField: "X-YouTube-Client-Name")
        req.setValue(ic.version, forHTTPHeaderField: "X-YouTube-Client-Version")
        req.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
        if let vd = visitorData, !vd.isEmpty {
            req.setValue(vd, forHTTPHeaderField: "X-Goog-Visitor-Id")
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            return (nil, "HTTP \(http.statusCode)")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return (nil, nil)
        }
        if let streamingData = json["streamingData"] as? [String: Any],
           let hls = (streamingData["hlsManifestUrl"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !hls.isEmpty {
            return (hls, nil)
        }
        let reason = (json["playabilityStatus"] as? [String: Any])?["reason"] as? String
        return (nil, reason)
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

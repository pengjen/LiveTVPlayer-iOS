import SwiftUI
import AVKit

struct VodDetailView: View {
    @EnvironmentObject var vodService: VodService
    @Environment(\.dismiss) private var dismiss

    let vodItem: VodItem
    let resumeGroup: Int
    let resumeEpisode: Int

    @State private var detail: VodItem?
    @State private var player = AVPlayer()
    @State private var groupIndex: Int = 0
    @State private var episodeIndex: Int = 0
    @State private var isFullscreen: Bool = false
    @State private var triedGroupsCount: Int = 0
    @State private var speedIndex: Int = 0
    @State private var isFavorite: Bool = false
    @State private var isLoading: Bool = true
    @State private var errorMsg: String?
    @State private var noticeBanner: String?
    @State private var endObserver: NSObjectProtocol?
    @State private var failObserver: NSObjectProtocol?
    @State private var statusObservation: NSKeyValueObservation?

    private let speeds: [Float] = [1.0, 1.25, 1.5, 2.0, 0.75]

    var body: some View {
        HStack(spacing: 0) {
            // Left: Video Player
            ZStack(alignment: .top) {
                VideoPlayer(player: player)
                    .background(Color.black)

                HStack(spacing: 10) {
                    Button("← 返回") {
                        if isFullscreen { isFullscreen = false } else { dismiss() }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.6))
                    .foregroundColor(.white)
                    .cornerRadius(8)

                    Text(playingTitle)
                        .font(.subheadline.bold())
                        .foregroundColor(.white)
                        .lineLimit(1)

                    Spacer()

                    Button("\(String(format: "%.2g", speeds[speedIndex]))x") {
                        speedIndex = (speedIndex + 1) % speeds.count
                        player.rate = speeds[speedIndex]
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.6))
                    .foregroundColor(.cyan)
                    .cornerRadius(8)

                    Button {
                        isFullscreen.toggle()
                    } label: {
                        Image(systemName: isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                            .foregroundColor(.white)
                            .padding(8)
                            .background(Color.black.opacity(0.6))
                            .cornerRadius(8)
                    }
                }
                .padding(12)

                if isLoading {
                    ProgressView().tint(.blue)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                if let notice = noticeBanner {
                    Text(notice)
                        .font(.caption.bold())
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.78))
                        .cornerRadius(10)
                        .padding(.top, 58)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Right: Info & Episodes
            if !isFullscreen {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(detail?.name ?? vodItem.name)
                            .font(.title3.bold())
                            .foregroundColor(.white)
                            .lineLimit(2)
                        Spacer()
                        Button(isFavorite ? "♥ 已收藏" : "♡ 收藏") {
                            let target = detail ?? vodItem
                            isFavorite = vodService.toggleFavorite(target)
                        }
                        .font(.caption.bold())
                        .foregroundColor(isFavorite ? .red : .gray)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.12))
                        .cornerRadius(8)
                    }

                    if let d = detail {
                        let meta = [d.year, d.area, d.typeName, d.remarks].filter { !$0.isEmpty }.joined(separator: " • ")
                        if !meta.isEmpty {
                            Text(meta).font(.caption).foregroundColor(.cyan)
                        }
                        Text(d.content.isEmpty ? "暫無簡介" : d.content)
                            .font(.caption)
                            .foregroundColor(.gray)
                            .lineLimit(3)
                    }

                    if let err = errorMsg {
                        Text(err).font(.caption).foregroundColor(.red)
                    }

                    Divider().background(Color.white.opacity(0.15))

                    if let groups = detail?.playGroups, !groups.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Array(groups.enumerated()), id: \.offset) { idx, grp in
                                    Button(grp.from) {
                                        groupIndex = idx
                                    }
                                    .font(.caption.bold())
                                    .foregroundColor(groupIndex == idx ? .blue : .white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(groupIndex == idx ? Color.blue.opacity(0.22) : Color.white.opacity(0.1))
                                    .cornerRadius(8)
                                }
                            }
                        }

                        let episodes = groups[min(groupIndex, groups.count - 1)].episodes
                        ScrollView {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 8)], spacing: 8) {
                                ForEach(Array(episodes.enumerated()), id: \.element.id) { epIdx, ep in
                                    let selected = epIdx == episodeIndex
                                    Button(ep.name) {
                                        playEpisode(groupIdx: groupIndex, epIdx: epIdx)
                                    }
                                    .font(.caption)
                                    .foregroundColor(selected ? .blue : .white)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .padding(.horizontal, 6)
                                    .background(selected ? Color.blue.opacity(0.22) : Color.white.opacity(0.08))
                                    .cornerRadius(8)
                                }
                            }
                        }
                    }

                    Spacer()
                }
                .padding(16)
                .frame(width: 360)
                .background(Color(red: 0.07, green: 0.09, blue: 0.13))
            }
        }
        .background(Color.black.ignoresSafeArea())
        .task {
            isFavorite = vodService.isFavorite(vodId: vodItem.vodId, siteApi: vodItem.siteApi)
            await loadDetail()
        }
        .onDisappear {
            player.pause()
            cleanupObservers()
        }
    }

    private var playingTitle: String {
        guard let groups = detail?.playGroups,
              groupIndex < groups.count,
              episodeIndex < groups[groupIndex].episodes.count else {
            return detail?.name ?? vodItem.name
        }
        return "\(detail?.name ?? vodItem.name) - \(groups[groupIndex].episodes[episodeIndex].name)"
    }

    private func loadDetail() async {
        isLoading = true
        do {
            let loaded = try await vodService.fetchVideoDetail(
                siteApi: vodItem.siteApi,
                siteKey: vodItem.siteKey,
                siteType: vodItem.siteType,
                vodId: vodItem.vodId
            )
            detail = loaded
            isLoading = false
            if !loaded.playGroups.isEmpty {
                var g = min(max(0, resumeGroup), loaded.playGroups.count - 1)
                if resumeGroup == 0 && !isDirectStreamGroup(loaded.playGroups[0]) {
                    if let preferred = loaded.playGroups.firstIndex(where: { isDirectStreamGroup($0) }) {
                        g = preferred
                    }
                }
                let eps = loaded.playGroups[g].episodes
                if !eps.isEmpty {
                    let e = min(max(0, resumeEpisode), eps.count - 1)
                    playEpisode(groupIdx: g, epIdx: e)
                }
            }
        } catch {
            isLoading = false
            errorMsg = "載入詳情失敗：\(error.localizedDescription)"
        }
    }

    private func isDirectStreamGroup(_ group: VodPlayGroup) -> Bool {
        if group.from.lowercased().contains("m3u8") { return true }
        let first = group.episodes.first?.url.components(separatedBy: "?").first?.lowercased() ?? ""
        return first.hasSuffix(".m3u8") || first.hasSuffix(".mp4") ||
            first.hasSuffix(".flv") || first.hasSuffix(".ts") || first.hasSuffix(".mkv")
    }

    private func playEpisode(groupIdx: Int, epIdx: Int, isFallback: Bool = false) {
        guard let groups = detail?.playGroups,
              groupIdx < groups.count,
              epIdx < groups[groupIdx].episodes.count else { return }
        if !isFallback { triedGroupsCount = 0 }
        groupIndex = groupIdx
        episodeIndex = epIdx
        let ep = groups[groupIdx].episodes[epIdx]

        // Automatically hide right-side menu and play fullscreen
        isFullscreen = true

        if let d = detail {
            vodService.saveHistory(WatchHistoryItem(
                vodId: d.vodId,
                siteKey: d.siteKey,
                siteApi: d.siteApi,
                siteType: d.siteType,
                name: d.name,
                pic: d.pic,
                remarks: d.remarks,
                lastEpisodeName: ep.name,
                lastPlayGroupIndex: groupIdx,
                lastEpisodeIndex: epIdx,
                updatedAt: Date().timeIntervalSince1970
            ))
        }

        guard let url = URL(string: ep.url) else {
            tryNextPlayGroup()
            return
        }
        cleanupObservers()
        let item = AVPlayerItem(url: url)
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { _ in
            if epIdx + 1 < groups[groupIdx].episodes.count {
                playEpisode(groupIdx: groupIdx, epIdx: epIdx + 1)
            }
        }
        failObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { _ in
            tryNextPlayGroup()
        }
        statusObservation = item.observe(\.status, options: [.new]) { observedItem, _ in
            if observedItem.status == .failed {
                DispatchQueue.main.async {
                    tryNextPlayGroup()
                }
            }
        }
        player.replaceCurrentItem(with: item)
        player.play()
        player.rate = speeds[speedIndex]
    }

    private func tryNextPlayGroup() {
        guard let groups = detail?.playGroups, !groups.isEmpty else { return }
        if triedGroupsCount + 1 < groups.count {
            triedGroupsCount += 1
            let nextIdx = (groupIndex + 1) % groups.count
            let nextGroup = groups[nextIdx]
            if !nextGroup.episodes.isEmpty {
                let safeEp = min(episodeIndex, nextGroup.episodes.count - 1)
                showNotice("無法播放目前片源，自動切換至：\(nextGroup.from)")
                playEpisode(groupIdx: nextIdx, epIdx: safeEp, isFallback: true)
                return
            }
        }
        showNotice("所有片源皆無法播放")
    }

    private func showNotice(_ text: String) {
        noticeBanner = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) {
            if noticeBanner == text { noticeBanner = nil }
        }
    }

    private func cleanupObservers() {
        if let obs = endObserver { NotificationCenter.default.removeObserver(obs); endObserver = nil }
        if let obs = failObserver { NotificationCenter.default.removeObserver(obs); failObserver = nil }
        statusObservation?.invalidate()
        statusObservation = nil
    }
}

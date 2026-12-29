import SwiftUI
import AVFoundation

struct VodDetailView: View {
    @EnvironmentObject var vodService: VodService
    @Environment(\.dismiss) private var dismiss

    let vodItem: VodItem
    let resumeGroup: Int
    let resumeEpisode: Int

    @State private var detail: VodItem?
    @State private var player = AVPlayer()
    @State private var isPlaying: Bool = false
    @State private var currentSec: Double = 0
    @State private var durationSec: Double = 0
    @State private var isSeeking: Bool = false

    @State private var groupIndex: Int = 0
    @State private var episodeIndex: Int = 0
    @State private var isFullscreen: Bool = false
    @State private var showControls: Bool = true
    @State private var showQuickBar: Bool = false
    @State private var triedGroupsCount: Int = 0
    @State private var speedIndex: Int = 0
    @State private var isFavorite: Bool = false
    @State private var isLoading: Bool = true
    @State private var errorMsg: String?
    @State private var noticeBanner: String?

    // Resume prompt state
    @State private var showResumePrompt: Bool = false
    @State private var resumeCountdown: Int = 5
    @State private var resumeTargetGroup: Int = 0
    @State private var resumeTargetEp: Int = 0
    @State private var resumeTargetSec: Double = 0
    @State private var resumePromptLabel: String = ""
    @State private var resumeTimer: Timer?
    @State private var progressTimer: Timer?
    @State private var hideControlsWorkItem: DispatchWorkItem?
    @State private var timeObserverToken: Any?

    @State private var endObserver: NSObjectProtocol?
    @State private var failObserver: NSObjectProtocol?
    @State private var statusObservation: NSKeyValueObservation?

    private let speeds: [Float] = [1.0, 1.25, 1.5, 2.0, 0.75]

    var body: some View {
        HStack(spacing: 0) {
            // Left: Custom AVPlayerSurface + Unified HUD
            ZStack {
                AVPlayerSurface(player: player)
                    .ignoresSafeArea()

                // Tap anywhere on video to toggle controls
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if showQuickBar {
                            withAnimation { showQuickBar = false }
                            return
                        }
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showControls.toggle()
                        }
                        if showControls && isFullscreen && isPlaying {
                            scheduleHideControls()
                        }
                    }

                // Unified Player Controls (Top Bar + Center Play/Pause/Seek + Bottom Progress)
                if !isFullscreen || showControls {
                    VStack(spacing: 0) {
                        // Top Bar
                        HStack(spacing: 10) {
                            Button(isFullscreen ? "← 返回選集" : "← 返回") {
                                if isFullscreen {
                                    setFullscreen(false)
                                } else {
                                    dismiss()
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.black.opacity(0.72))
                            .foregroundColor(.white)
                            .cornerRadius(8)

                            Text(playingTitle)
                                .font(.subheadline.bold())
                                .foregroundColor(.white)
                                .lineLimit(1)

                            Spacer()

                            if isFullscreen {
                                Button("選集 / 倍速") {
                                    withAnimation { showQuickBar.toggle() }
                                    hideControlsWorkItem?.cancel()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Color.black.opacity(0.72))
                                .foregroundColor(.white)
                                .cornerRadius(8)
                            }

                            Button("\(String(format: "%.2g", speeds[speedIndex]))x") {
                                speedIndex = (speedIndex + 1) % speeds.count
                                if isPlaying { player.rate = speeds[speedIndex] }
                                scheduleHideControlsIfNeeded()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Color.black.opacity(0.72))
                            .foregroundColor(.cyan)
                            .cornerRadius(8)

                            Button {
                                setFullscreen(!isFullscreen)
                            } label: {
                                Image(systemName: isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                                    .foregroundColor(.white)
                                    .padding(9)
                                    .background(Color.black.opacity(0.72))
                                    .cornerRadius(8)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 14)

                        Spacer()

                        // Center Play / Pause / -10s / +10s
                        if !showResumePrompt && !isLoading {
                            HStack(spacing: 36) {
                                Button {
                                    seekBy(-10)
                                } label: {
                                    Image(systemName: "gobackward.10")
                                        .font(.system(size: 28, weight: .semibold))
                                        .foregroundColor(.white)
                                        .padding(14)
                                        .background(Color.black.opacity(0.55))
                                        .clipShape(Circle())
                                }

                                Button {
                                    togglePlayPause()
                                } label: {
                                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                        .font(.system(size: 36, weight: .bold))
                                        .foregroundColor(.white)
                                        .padding(20)
                                        .background(Color.black.opacity(0.65))
                                        .clipShape(Circle())
                                }

                                Button {
                                    seekBy(10)
                                } label: {
                                    Image(systemName: "goforward.10")
                                        .font(.system(size: 28, weight: .semibold))
                                        .foregroundColor(.white)
                                        .padding(14)
                                        .background(Color.black.opacity(0.55))
                                        .clipShape(Circle())
                                }
                            }
                        }

                        Spacer()

                        // Bottom Seekbar
                        if !showQuickBar && durationSec > 0 {
                            HStack(spacing: 12) {
                                Text(formatSeconds(currentSec))
                                    .font(.caption.monospacedDigit())
                                    .foregroundColor(.white)
                                Slider(
                                    value: Binding(
                                        get: { currentSec },
                                        set: { newVal in
                                            isSeeking = true
                                            currentSec = newVal
                                        }
                                    ),
                                    in: 0...max(durationSec, 1),
                                    onEditingChanged: { editing in
                                        if !editing {
                                            player.seek(to: CMTime(seconds: currentSec, preferredTimescale: 1))
                                            isSeeking = false
                                            scheduleHideControlsIfNeeded()
                                        } else {
                                            hideControlsWorkItem?.cancel()
                                        }
                                    }
                                )
                                .tint(.cyan)
                                Text(formatSeconds(durationSec))
                                    .font(.caption.monospacedDigit())
                                    .foregroundColor(.gray)
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(Color.black.opacity(0.65))
                        }
                    }
                }

                // Bottom Quick Bar in Fullscreen
                if isFullscreen && showQuickBar, let groups = detail?.playGroups, groupIndex < groups.count {
                    VStack {
                        Spacer()
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Text("播放倍速：")
                                    .font(.caption)
                                    .foregroundColor(.gray)
                                ForEach(Array(speeds.enumerated()), id: \.offset) { idx, spd in
                                    Button("\(String(format: "%.2g", spd))x") {
                                        speedIndex = idx
                                        if isPlaying { player.rate = spd }
                                    }
                                    .font(.caption.bold())
                                    .foregroundColor(speedIndex == idx ? .cyan : .white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.white.opacity(speedIndex == idx ? 0.22 : 0.1))
                                    .cornerRadius(8)
                                }
                                Spacer()
                                Button("收起") { showQuickBar = false }
                                    .font(.caption)
                                    .foregroundColor(.gray)
                            }

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(Array(groups[groupIndex].episodes.enumerated()), id: \.element.id) { epIdx, ep in
                                        let selected = epIdx == episodeIndex
                                        Button(ep.name) {
                                            showQuickBar = false
                                            playEpisode(groupIdx: groupIndex, epIdx: epIdx, seekSec: 0, enterFullscreen: true)
                                        }
                                        .font(.caption.bold())
                                        .foregroundColor(selected ? .cyan : .white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(selected ? Color.blue.opacity(0.28) : Color.white.opacity(0.12))
                                        .cornerRadius(8)
                                    }
                                }
                            }
                        }
                        .padding(14)
                        .background(Color(red: 0.07, green: 0.09, blue: 0.13).opacity(0.94))
                    }
                }

                // Resume Prompt Overlay
                if showResumePrompt {
                    VStack(spacing: 14) {
                        Text(resumePromptLabel)
                            .font(.headline)
                            .foregroundColor(.white)
                        HStack(spacing: 14) {
                            Button("繼續播放 (\(resumeCountdown)s)") {
                                triggerResume()
                            }
                            .font(.subheadline.bold())
                            .foregroundColor(.cyan)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Color.blue.opacity(0.28))
                            .cornerRadius(8)

                            Button("從頭開始") {
                                stopResumeTimer()
                                showResumePrompt = false
                                playEpisode(groupIdx: groupIndex, epIdx: 0, seekSec: 0, enterFullscreen: true)
                            }
                            .font(.subheadline)
                            .foregroundColor(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.14))
                            .cornerRadius(8)
                        }
                    }
                    .padding(22)
                    .background(Color(red: 0.07, green: 0.09, blue: 0.13).opacity(0.92))
                    .cornerRadius(14)
                }

                if isLoading {
                    ProgressView().tint(.blue)
                }

                if let notice = noticeBanner {
                    VStack {
                        Text(notice)
                            .font(.caption.bold())
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.black.opacity(0.78))
                            .cornerRadius(10)
                            .padding(.top, 58)
                        Spacer()
                    }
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
                                        playEpisode(groupIdx: groupIndex, epIdx: epIdx, seekSec: 0, enterFullscreen: true)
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
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .task {
            isFavorite = vodService.isFavorite(vodId: vodItem.vodId, siteApi: vodItem.siteApi)
            setupPeriodicTimeObserver()
            await loadDetail()
        }
        .onDisappear {
            saveCurrentPosition()
            player.pause()
            stopResumeTimer()
            progressTimer?.invalidate()
            if let token = timeObserverToken {
                player.removeTimeObserver(token)
                timeObserverToken = nil
            }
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

    private func setupPeriodicTimeObserver() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 2)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { time in
            guard !isSeeking else { return }
            let sec = time.seconds
            if sec.isFinite { currentSec = max(0, sec) }
            if let dur = player.currentItem?.duration.seconds, dur.isFinite, dur > 0 {
                durationSec = dur
            }
            isPlaying = player.timeControlStatus == .playing
        }
    }

    private func togglePlayPause() {
        if isPlaying {
            player.pause()
            isPlaying = false
            showControls = true
            hideControlsWorkItem?.cancel()
        } else {
            player.play()
            player.rate = speeds[speedIndex]
            isPlaying = true
            scheduleHideControlsIfNeeded()
        }
    }

    private func seekBy(_ delta: Double) {
        let target = max(0, currentSec + delta)
        currentSec = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 1))
        scheduleHideControlsIfNeeded()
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
            guard !loaded.playGroups.isEmpty else { return }

            var g = min(max(0, resumeGroup), loaded.playGroups.count - 1)
            if resumeGroup == 0 && !isDirectStreamGroup(loaded.playGroups[0]) {
                if let preferred = loaded.playGroups.firstIndex(where: { isDirectStreamGroup($0) }) {
                    g = preferred
                }
            }
            groupIndex = g
            setFullscreen(false)

            if let saved = vodService.getHistoryItem(vodId: loaded.vodId, siteApi: loaded.siteApi),
               saved.lastPositionSeconds > 5 || saved.lastEpisodeIndex > 0 {
                let hg = min(max(0, saved.lastPlayGroupIndex), loaded.playGroups.count - 1)
                let heps = loaded.playGroups[hg].episodes
                let he = min(max(0, saved.lastEpisodeIndex), max(0, heps.count - 1))
                startResumeCountdown(group: hg, ep: he, epName: saved.lastEpisodeName, sec: saved.lastPositionSeconds)
            } else if resumeEpisode > 0 {
                let eps = loaded.playGroups[g].episodes
                if !eps.isEmpty {
                    let e = min(max(0, resumeEpisode), eps.count - 1)
                    playEpisode(groupIdx: g, epIdx: e, seekSec: 0, enterFullscreen: true)
                }
            }
        } catch {
            isLoading = false
            errorMsg = "載入詳情失敗：\(error.localizedDescription)"
        }
    }

    private func startResumeCountdown(group: Int, ep: Int, epName: String, sec: Double) {
        resumeTargetGroup = group
        resumeTargetEp = ep
        resumeTargetSec = sec
        let timeStr = sec > 0 ? " \(formatSeconds(sec))" : ""
        resumePromptLabel = "上次觀看到「\(epName)」\(timeStr)"
        resumeCountdown = 5
        showResumePrompt = true

        stopResumeTimer()
        resumeTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            Task { @MainActor in
                if !showResumePrompt {
                    stopResumeTimer()
                    return
                }
                if resumeCountdown <= 1 {
                    triggerResume()
                } else {
                    resumeCountdown -= 1
                }
            }
        }
    }

    private func triggerResume() {
        stopResumeTimer()
        showResumePrompt = false
        playEpisode(groupIdx: resumeTargetGroup, epIdx: resumeTargetEp, seekSec: resumeTargetSec, enterFullscreen: true)
    }

    private func stopResumeTimer() {
        resumeTimer?.invalidate()
        resumeTimer = nil
    }

    private func formatSeconds(_ totalSec: Double) -> String {
        let s = max(0, Int(totalSec))
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
    }

    private func isDirectStreamGroup(_ group: VodPlayGroup) -> Bool {
        if group.from.lowercased().contains("m3u8") { return true }
        let first = group.episodes.first?.url.components(separatedBy: "?").first?.lowercased() ?? ""
        return first.hasSuffix(".m3u8") || first.hasSuffix(".mp4") ||
            first.hasSuffix(".flv") || first.hasSuffix(".ts") || first.hasSuffix(".mkv")
    }

    private func playEpisode(groupIdx: Int, epIdx: Int, seekSec: Double = 0, enterFullscreen: Bool = true, isFallback: Bool = false) {
        guard let groups = detail?.playGroups,
              groupIdx < groups.count,
              epIdx < groups[groupIdx].episodes.count else { return }
        if !isFallback { triedGroupsCount = 0 }
        stopResumeTimer()
        showResumePrompt = false

        groupIndex = groupIdx
        episodeIndex = epIdx
        let ep = groups[groupIdx].episodes[epIdx]

        if enterFullscreen {
            setFullscreen(true)
        }

        saveCurrentPosition(overrideEpisodeName: ep.name, overrideSec: seekSec)
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { _ in
            Task { @MainActor in saveCurrentPosition() }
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
                playEpisode(groupIdx: groupIdx, epIdx: epIdx + 1, seekSec: 0, enterFullscreen: isFullscreen)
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
        if seekSec > 0 {
            player.seek(to: CMTime(seconds: seekSec, preferredTimescale: 1))
        }
        player.play()
        player.rate = speeds[speedIndex]
        isPlaying = true
        scheduleHideControlsIfNeeded()
    }

    private func saveCurrentPosition(overrideEpisodeName: String? = nil, overrideSec: Double? = nil) {
        guard let d = detail,
              let groups = detail?.playGroups,
              groupIndex < groups.count,
              episodeIndex < groups[groupIndex].episodes.count else { return }
        let ep = groups[groupIndex].episodes[episodeIndex]
        let curSec = overrideSec ?? max(0, player.currentTime().seconds.isFinite ? player.currentTime().seconds : 0)
        vodService.saveHistory(WatchHistoryItem(
            vodId: d.vodId,
            siteKey: d.siteKey,
            siteApi: d.siteApi,
            siteType: d.siteType,
            name: d.name,
            pic: d.pic,
            remarks: d.remarks,
            lastEpisodeName: overrideEpisodeName ?? ep.name,
            lastPlayGroupIndex: groupIndex,
            lastEpisodeIndex: episodeIndex,
            lastPositionSeconds: curSec,
            updatedAt: Date().timeIntervalSince1970
        ))
    }

    private func setFullscreen(_ fullscreen: Bool) {
        isFullscreen = fullscreen
        if fullscreen {
            showControls = true
            scheduleHideControlsIfNeeded()
        } else {
            hideControlsWorkItem?.cancel()
            showControls = true
            showQuickBar = false
        }
    }

    private func scheduleHideControlsIfNeeded() {
        if isFullscreen {
            scheduleHideControls()
        }
    }

    private func scheduleHideControls() {
        hideControlsWorkItem?.cancel()
        let item = DispatchWorkItem {
            if isFullscreen && isPlaying && !showQuickBar {
                withAnimation(.easeOut(duration: 0.25)) {
                    showControls = false
                }
            }
        }
        hideControlsWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5, execute: item)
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
                playEpisode(groupIdx: nextIdx, epIdx: safeEp, seekSec: 0, enterFullscreen: isFullscreen, isFallback: true)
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

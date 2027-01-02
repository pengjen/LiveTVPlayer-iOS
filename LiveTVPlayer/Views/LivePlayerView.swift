import SwiftUI
import AVFoundation

struct LivePlayerView: View {
    @EnvironmentObject var store: LiveSourceStore
    let onGoHome: () -> Void
    let onSwitchToVod: () -> Void

    @State private var player = AVPlayer()
    @State private var categories: [ChannelCategory] = []
    @State private var categoryIndex: Int = 0
    @State private var channelIndex: Int = 0
    @State private var urlIndex: Int = 0
    @State private var playingChannel: Channel?

    @State private var showLeftPanel: Bool = false
    @State private var showTopHud: Bool = false
    @State private var showChannelHud: Bool = false
    @State private var statusMessage: String? = "正在載入直播源..."
    @State private var isLoading: Bool = true
    @State private var showSettings: Bool = false

    @State private var hideWorkItem: DispatchWorkItem?
    @State private var hudWorkItem: DispatchWorkItem?
    @State private var failureObserver: NSObjectProtocol?
    @State private var resolveTask: Task<Void, Never>?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                AVPlayerSurface(player: player)
                    .ignoresSafeArea()

                // Gesture Layer
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        let isLeft = location.x < geo.size.width * 0.5
                        if showLeftPanel {
                            hideAllPanels()
                        } else if isLeft {
                            openLeftPanel()
                        } else {
                            if showTopHud {
                                hideAllPanels()
                            } else {
                                showTopHud = true
                                showBriefHud()
                                scheduleAutoHide()
                            }
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 30)
                            .onEnded { value in
                                let isLeft = value.startLocation.x < geo.size.width * 0.55
                                guard isLeft, !categories.isEmpty else { return }
                                let dx = value.translation.width
                                let dy = value.translation.height
                                if abs(dy) > abs(dx) && abs(dy) > 45 {
                                    switchChannel(delta: dy < 0 ? 1 : -1)
                                } else if abs(dx) > abs(dy) && abs(dx) > 45 {
                                    if !showLeftPanel { openLeftPanel() }
                                    switchCategory(delta: dx > 0 ? -1 : 1)
                                }
                            }
                    )

                // Center Loading / Error
                if let msg = statusMessage {
                    VStack(spacing: 10) {
                        if isLoading {
                            ProgressView()
                                .tint(.blue)
                        }
                        Text(msg)
                            .font(.subheadline)
                            .foregroundColor(.white)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 16)
                    .background(Color(red: 0.07, green: 0.09, blue: 0.13).opacity(0.85))
                    .cornerRadius(14)
                }

                // Bottom-Right Brief Channel HUD
                if showChannelHud, let ch = playingChannel {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            VStack(alignment: .leading, spacing: 3) {
                                Text(ch.category)
                                    .font(.caption.bold())
                                    .foregroundColor(.cyan)
                                Text(ch.name)
                                    .font(.title3.bold())
                                    .foregroundColor(.white)
                                Text(ch.urls.count > 1 ? "線路 \(urlIndex + 1) / \(ch.urls.count)" : store.activeSource.name)
                                    .font(.caption2)
                                    .foregroundColor(.gray)
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 12)
                            .background(Color(red: 0.07, green: 0.09, blue: 0.13).opacity(0.85))
                            .cornerRadius(14)
                            .padding(24)
                        }
                    }
                }

                // Top-Right Auto-Hiding HUD
                if showTopHud {
                    VStack {
                        HStack {
                            Spacer()
                            HStack(spacing: 10) {
                                Button("首頁") { onGoHome() }
                                    .buttonStyle(HudChipStyle(color: .white))
                                Button("影視點播") { onSwitchToVod() }
                                    .buttonStyle(HudChipStyle(color: .blue))
                                if let ch = playingChannel, ch.urls.count > 1 {
                                    Button("線路 \(urlIndex + 1)/\(ch.urls.count)") {
                                        urlIndex = (urlIndex + 1) % ch.urls.count
                                        playCurrent(resetUrl: false)
                                        scheduleAutoHide()
                                    }
                                    .buttonStyle(HudChipStyle(color: .cyan))
                                }
                                Button {
                                    scheduleAutoHide()
                                    Task { await loadActiveSource() }
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .foregroundColor(.white)
                                }
                                Button {
                                    hideWorkItem?.cancel()
                                    showSettings = true
                                } label: {
                                    Image(systemName: "gearshape.fill")
                                        .foregroundColor(.white)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color(red: 0.07, green: 0.09, blue: 0.13).opacity(0.85))
                            .cornerRadius(14)
                            .padding(18)
                        }
                        Spacer()
                    }
                }

                // Left-Side Auto-Hiding Channel & Category Drawer
                if showLeftPanel {
                    HStack(spacing: 0) {
                        leftDrawer
                            .frame(width: 320)
                            .background(Color(red: 0.07, green: 0.09, blue: 0.13).opacity(0.92))
                            .transition(.move(edge: .leading))
                        Spacer()
                    }
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            LiveSettingsView(onSourceChanged: {
                Task { await loadActiveSource() }
            })
            .environmentObject(store)
        }
        .task {
            await loadActiveSource()
        }
        .onDisappear {
            player.pause()
            if let obs = failureObserver {
                NotificationCenter.default.removeObserver(obs)
            }
        }
    }

    private var leftDrawer: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    switchCategory(delta: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .foregroundColor(.white)
                        .padding(8)
                }

                Spacer()
                Text(currentCategoryTitle)
                    .font(.headline)
                    .foregroundColor(.white)
                    .lineLimit(1)
                Spacer()

                Button {
                    switchCategory(delta: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .foregroundColor(.white)
                        .padding(8)
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 12)

            Text("上下選台 • 左右滑動切換分類")
                .font(.caption2)
                .foregroundColor(.gray)
                .padding(.bottom, 8)

            Divider().background(Color.white.opacity(0.15))

            TabView(selection: $categoryIndex) {
                ForEach(Array(categories.enumerated()), id: \.offset) { catIdx, cat in
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(Array(cat.channels.enumerated()), id: \.element.id) { chIdx, ch in
                                let selected = playingChannel?.name == ch.name && playingChannel?.category == ch.category
                                Button {
                                    categoryIndex = catIdx
                                    channelIndex = chIdx
                                    playCurrent(resetUrl: true)
                                    scheduleAutoHide()
                                } label: {
                                    HStack {
                                        Text("\(chIdx + 1)")
                                            .font(.caption)
                                            .foregroundColor(.gray)
                                            .frame(width: 28, alignment: .leading)
                                        Text(ch.name)
                                            .font(.subheadline)
                                            .foregroundColor(selected ? .blue : .white)
                                            .lineLimit(1)
                                        Spacer()
                                        if ch.urls.count > 1 {
                                            Text("\(ch.urls.count)線")
                                                .font(.caption2)
                                                .foregroundColor(.gray)
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(selected ? Color.blue.opacity(0.22) : Color.white.opacity(0.08))
                                    .cornerRadius(10)
                                }
                            }
                        }
                        .padding(10)
                    }
                    .tag(catIdx)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .onChange(of: categoryIndex) { _ in
                scheduleAutoHide()
            }

            Divider().background(Color.white.opacity(0.15))

            HStack {
                Text(store.activeSource.name)
                    .font(.caption)
                    .foregroundColor(.gray)
                    .lineLimit(1)
                Spacer()
                Button("設定 / 換源") {
                    hideWorkItem?.cancel()
                    showSettings = true
                }
                .font(.caption.bold())
                .foregroundColor(.blue)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.12))
                .cornerRadius(8)
            }
            .padding(12)
        }
    }

    private var currentCategoryTitle: String {
        guard !categories.isEmpty, categoryIndex < categories.count else { return "載入中..." }
        return "\(categories[categoryIndex].name) (\(categoryIndex + 1)/\(categories.count))"
    }

    private func loadActiveSource() async {
        let src = store.activeSource
        isLoading = true
        statusMessage = "正在載入「\(src.name)」..."
        do {
            let loaded = try await store.fetchCategories(for: src)
            categories = loaded
            let (lastCat, lastChan) = store.getLastChannel(sourceId: src.id)
            categoryIndex = loaded.firstIndex(where: { $0.name == lastCat }) ?? 0
            let channels = loaded[categoryIndex].channels
            channelIndex = channels.firstIndex(where: { $0.name == lastChan }) ?? 0
            playCurrent(resetUrl: true)
        } catch {
            isLoading = false
            statusMessage = "載入失敗：\(error.localizedDescription)"
        }
    }

    private func playCurrent(resetUrl: Bool) {
        guard categoryIndex < categories.count,
              channelIndex < categories[categoryIndex].channels.count else { return }
        let ch = categories[categoryIndex].channels[channelIndex]
        if resetUrl { urlIndex = 0 }
        playingChannel = ch
        store.saveLastChannel(sourceId: store.activeSource.id, category: ch.category, channel: ch.name)

        guard urlIndex < ch.urls.count else { return }
        let rawUrl = ch.urls[urlIndex]
        resolveTask?.cancel()
        showBriefHud()

        if !YouTubeResolver.isYouTubeUrl(rawUrl) {
            guard let url = URL(string: rawUrl) else {
                tryNextBackupOrShowError()
                return
            }
            startPlayback(url: url)
            return
        }

        isLoading = true
        statusMessage = "正在解析 YouTube 直播：\(ch.name)..."
        resolveTask = Task {
            do {
                let hlsStr = try await YouTubeResolver.resolveLiveHlsUrl(rawUrl)
                guard !Task.isCancelled, let hlsUrl = URL(string: hlsStr) else { return }
                await MainActor.run {
                    startPlayback(url: hlsUrl)
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    tryNextBackupOrShowError()
                }
            }
        }
    }

    private func startPlayback(url: URL) {
        isLoading = false
        statusMessage = nil

        if let obs = failureObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        let item = AVPlayerItem(url: url)
        failureObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { _ in
            tryNextBackupOrShowError()
        }
        player.replaceCurrentItem(with: item)
        player.play()
    }

    private func tryNextBackupOrShowError() {
        guard let ch = playingChannel else { return }
        if urlIndex + 1 < ch.urls.count {
            urlIndex += 1
            playCurrent(resetUrl: false)
        } else {
            isLoading = false
            statusMessage = "\(ch.name)\n無法播放此線路"
        }
    }

    private func switchChannel(delta: Int) {
        guard categoryIndex < categories.count else { return }
        let count = categories[categoryIndex].channels.count
        guard count > 0 else { return }
        channelIndex = ((channelIndex + delta) % count + count) % count
        playCurrent(resetUrl: true)
    }

    private func switchCategory(delta: Int) {
        guard !categories.isEmpty else { return }
        let count = categories.count
        categoryIndex = ((categoryIndex + delta) % count + count) % count
        scheduleAutoHide()
    }

    private func openLeftPanel() {
        withAnimation(.easeOut(duration: 0.2)) {
            showLeftPanel = true
            showTopHud = true
        }
        scheduleAutoHide()
    }

    private func hideAllPanels() {
        hideWorkItem?.cancel()
        withAnimation(.easeIn(duration: 0.2)) {
            showLeftPanel = false
            showTopHud = false
        }
    }

    private func scheduleAutoHide() {
        hideWorkItem?.cancel()
        let item = DispatchWorkItem { hideAllPanels() }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(store.autoHideSeconds), execute: item)
    }

    private func showBriefHud() {
        hudWorkItem?.cancel()
        showChannelHud = true
        let item = DispatchWorkItem { showChannelHud = false }
        hudWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2, execute: item)
    }
}

private struct HudChipStyle: ButtonStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.caption.bold())
            .foregroundColor(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.white.opacity(configuration.isPressed ? 0.25 : 0.14))
            .cornerRadius(8)
    }
}

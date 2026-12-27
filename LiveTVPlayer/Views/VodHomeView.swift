import SwiftUI

struct VodHomeView: View {
    @EnvironmentObject var liveStore: LiveSourceStore
    @EnvironmentObject var vodService: VodService
    let onGoHome: () -> Void
    let onSwitchToLive: () -> Void

    @State private var repoSites: [TvBoxSite] = []
    @State private var currentSite: TvBoxSite?
    @State private var categories: [VodCategory] = []
    @State private var selectedCategoryId: String = "all"
    @State private var videos: [VodItem] = []
    @State private var searchQuery: String = ""
    @State private var currentPage: Int = 1
    @State private var isLoading: Bool = false
    @State private var emptyMessage: String?

    @State private var showSitePicker: Bool = false
    @State private var subRepoChoices: [TvBoxRepo] = []
    @State private var showSubRepoPicker: Bool = false
    @State private var showRepoSettings: Bool = false
    @State private var showHistorySheet: Bool = false
    @State private var showFavoritesSheet: Bool = false

    @State private var selectedDetail: DetailLaunch?

    private struct DetailLaunch: Identifiable {
        let id = UUID()
        let item: VodItem
        let resumeGroup: Int
        let resumeEp: Int
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Bar
            HStack(spacing: 10) {
                Button("← 首頁") { onGoHome() }
                    .buttonStyle(TopBarButtonStyle(color: .white))
                Button("電視直播") { onSwitchToLive() }
                    .buttonStyle(TopBarButtonStyle(color: .cyan))
                Button("站點：\(currentSite?.name ?? "未選擇") ▾") {
                    showSitePicker = true
                }
                .buttonStyle(TopBarButtonStyle(color: .white))

                HStack {
                    TextField("搜尋電影、劇集（繁簡皆可）...", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .foregroundColor(.white)
                        .onSubmit { Task { await performSearch() } }
                    Button {
                        Task { await performSearch() }
                    } label: {
                        Image(systemName: "magnifyingglass").foregroundColor(.white)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.12))
                .cornerRadius(8)

                Button { showHistorySheet = true } label: {
                    Image(systemName: "clock.arrow.circlepath").foregroundColor(.white)
                }
                Button { showFavoritesSheet = true } label: {
                    Image(systemName: "heart.fill").foregroundColor(.red)
                }
                Button("影視倉設定") { showRepoSettings = true }
                    .buttonStyle(TopBarButtonStyle(color: .blue))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(red: 0.07, green: 0.09, blue: 0.13))

            // Category Strip
            if !categories.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(categories) { cat in
                            let selected = cat.typeId == selectedCategoryId
                            Button(cat.typeName) {
                                selectedCategoryId = cat.typeId
                                currentPage = 1
                                Task { await loadCategory(reset: true) }
                            }
                            .font(.caption.bold())
                            .foregroundColor(selected ? .blue : .white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(selected ? Color.blue.opacity(0.22) : Color.white.opacity(0.08))
                            .cornerRadius(8)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                .background(Color(red: 0.055, green: 0.07, blue: 0.105))
            }

            Divider().background(Color.white.opacity(0.15))

            // Poster Grid
            ZStack {
                if let msg = emptyMessage, videos.isEmpty && !isLoading {
                    VStack(spacing: 14) {
                        Text(msg)
                            .foregroundColor(.gray)
                            .multilineTextAlignment(.center)
                        Button("前往影視倉設定") { showRepoSettings = true }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding()
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 14) {
                            ForEach(videos) { item in
                                Button {
                                    selectedDetail = DetailLaunch(item: item, resumeGroup: 0, resumeEp: 0)
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        ZStack(alignment: .bottomTrailing) {
                                            AsyncImage(url: URL(string: item.pic)) { phase in
                                                switch phase {
                                                case .success(let image):
                                                    image.resizable().scaledToFill()
                                                default:
                                                    Color.white.opacity(0.08)
                                                        .overlay(Image(systemName: "film").foregroundColor(.gray))
                                                }
                                            }
                                            .frame(height: 210)
                                            .clipped()
                                            .cornerRadius(8)

                                            if !item.remarks.isEmpty {
                                                Text(item.remarks)
                                                    .font(.caption2.bold())
                                                    .foregroundColor(.cyan)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(Color.black.opacity(0.75))
                                                    .cornerRadius(4)
                                                    .padding(5)
                                            }
                                        }

                                        Text(item.name)
                                            .font(.caption.bold())
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                    }
                                    .padding(6)
                                    .background(Color.white.opacity(0.06))
                                    .cornerRadius(10)
                                }
                                .onAppear {
                                    if item.id == videos.last?.id && !isLoading {
                                        currentPage += 1
                                        Task { await loadCategory(reset: false) }
                                    }
                                }
                            }
                        }
                        .padding(16)
                    }
                }

                if isLoading {
                    ProgressView().tint(.blue)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .sheet(isPresented: $showRepoSettings) {
            RepoSettingsView(
                onRepoSelected: { repo in Task { await loadRepo(repo) } },
                onCustomSiteAdded: { site in
                    repoSites = [site] + repoSites
                    Task { await selectSite(site) }
                }
            )
            .environmentObject(vodService)
        }
        .sheet(isPresented: $showHistorySheet) {
            VodListSheetView(isHistoryMode: true) { item, g, e in
                selectedDetail = DetailLaunch(item: item, resumeGroup: g, resumeEp: e)
            }
            .environmentObject(vodService)
        }
        .sheet(isPresented: $showFavoritesSheet) {
            VodListSheetView(isHistoryMode: false) { item, g, e in
                selectedDetail = DetailLaunch(item: item, resumeGroup: g, resumeEp: e)
            }
            .environmentObject(vodService)
        }
        .fullScreenCover(item: $selectedDetail) { launch in
            VodDetailView(vodItem: launch.item, resumeGroup: launch.resumeGroup, resumeEpisode: launch.resumeEp)
                .environmentObject(vodService)
        }
        .confirmationDialog("選擇點播站點", isPresented: $showSitePicker) {
            ForEach(availableSites) { site in
                Button(site.isStandardCms ? site.name : "\(site.name) [需外掛爬蟲]") {
                    Task { await selectSite(site) }
                }
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("選擇子倉", isPresented: $showSubRepoPicker) {
            ForEach(subRepoChoices) { sub in
                Button(sub.name) {
                    Task { await loadRepo(sub) }
                }
            }
            Button("取消", role: .cancel) {}
        }
        .task {
            await loadInitial()
        }
    }

    private var availableSites: [TvBoxSite] {
        (vodService.customSites + repoSites)
            .sorted { ($0.isStandardCms ? 0 : 1) < ($1.isStandardCms ? 0 : 1) }
    }

    private func loadInitial() async {
        if let repo = vodService.repos.first(where: { $0.id == vodService.activeRepoId }) ?? vodService.repos.first {
            await loadRepo(repo)
        } else if let site = vodService.customSites.first {
            repoSites = vodService.customSites
            await selectSite(site)
        } else {
            emptyMessage = "尚未設定影視倉或點播站點\n點擊右上角「影視倉設定」即可匯入 TVBox 單倉／多倉網址或 CMS 站點"
        }
    }

    private func loadRepo(_ repo: TvBoxRepo) async {
        isLoading = true
        emptyMessage = nil
        do {
            let config = try await vodService.fetchTvBoxConfig(url: repo.url)
            isLoading = false
            if config.isMultiRepo {
                subRepoChoices = config.subRepos
                showSubRepoPicker = true
                return
            }
            liveStore.importSources(config.lives)
            repoSites = (vodService.customSites + config.sites)
                .sorted { ($0.isStandardCms ? 0 : 1) < ($1.isStandardCms ? 0 : 1) }
            let lastKey = vodService.getLastSiteKey()
            let target = repoSites.first(where: { $0.isStandardCms && $0.key == lastKey })
                ?? repoSites.first(where: { $0.isStandardCms })
                ?? repoSites.first
            if let t = target {
                await selectSite(t)
            } else {
                emptyMessage = "此影視倉沒有找到點播站點"
            }
        } catch {
            isLoading = false
            emptyMessage = "載入影視倉失敗：\(error.localizedDescription)"
        }
    }

    private func selectSite(_ site: TvBoxSite) async {
        currentSite = site
        vodService.saveLastSiteKey(site.key)
        guard site.isStandardCms else {
            categories = []
            videos = []
            emptyMessage = "「\(site.name)」為第三方外掛爬蟲站點，iPadOS 版僅支援標準 CMS JSON 站點。\n請點擊上方「站點」切換其他可用站點。"
            return
        }
        selectedCategoryId = "all"
        currentPage = 1
        isLoading = true
        emptyMessage = nil
        do {
            let (cats, items) = try await vodService.fetchCategoriesAndHome(site: site)
            categories = cats
            videos = items
            isLoading = false
            if items.isEmpty { emptyMessage = "此站點目前沒有影片資料" }
        } catch {
            isLoading = false
            emptyMessage = "載入站點失敗：\(error.localizedDescription)"
        }
    }

    private func loadCategory(reset: Bool) async {
        guard let site = currentSite, site.isStandardCms else { return }
        if reset { isLoading = true; emptyMessage = nil }
        do {
            let items = try await vodService.fetchCategoryVideos(site: site, typeId: selectedCategoryId, page: currentPage)
            if reset {
                videos = items
                if items.isEmpty { emptyMessage = "此分類暫無影片" }
            } else {
                videos.append(contentsOf: items)
            }
            isLoading = false
        } catch {
            isLoading = false
            if reset { emptyMessage = "載入失敗：\(error.localizedDescription)" }
        }
    }

    private func performSearch() async {
        let kw = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty, let site = currentSite, site.isStandardCms else { return }
        isLoading = true
        emptyMessage = nil
        do {
            let items = try await vodService.searchVideos(site: site, keyword: kw)
            videos = items
            isLoading = false
            if items.isEmpty { emptyMessage = "找不到與「\(kw)」相關的影片" }
        } catch {
            isLoading = false
            emptyMessage = "搜尋失敗：\(error.localizedDescription)"
        }
    }
}

private struct TopBarButtonStyle: ButtonStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.caption.bold())
            .foregroundColor(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.white.opacity(configuration.isPressed ? 0.22 : 0.12))
            .cornerRadius(8)
    }
}

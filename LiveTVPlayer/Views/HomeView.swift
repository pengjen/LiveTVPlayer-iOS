import SwiftUI

enum AppMode: Hashable {
    case home
    case live
    case vod
}

struct HomeView: View {
    @EnvironmentObject var liveStore: LiveSourceStore
    @EnvironmentObject var vodService: VodService
    @State private var mode: AppMode = .home

    var body: some View {
        Group {
            switch mode {
            case .home:
                modeSelectionView
            case .live:
                LivePlayerView(onGoHome: { mode = .home }, onSwitchToVod: { mode = .vod })
            case .vod:
                VodHomeView(onGoHome: { mode = .home }, onSwitchToLive: { mode = .live })
            }
        }
        .background(Color(red: 0.043, green: 0.055, blue: 0.078).ignoresSafeArea())
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
    }

    private var modeSelectionView: some View {
        VStack(spacing: 28) {
            VStack(spacing: 6) {
                Text("極簡網路電視 & 影視倉")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundColor(.white)
                Text("請選擇要進入的觀看模式")
                    .font(.subheadline)
                    .foregroundColor(.gray)
            }

            HStack(spacing: 28) {
                Button {
                    mode = .live
                } label: {
                    VStack(spacing: 14) {
                        Image(systemName: "tv")
                            .font(.system(size: 48))
                            .foregroundColor(.cyan)
                        Text("電視直播")
                            .font(.title2.bold())
                            .foregroundColor(.white)
                        Text("網路直播頻道 • 左側滑動選台與換分類")
                            .font(.caption)
                            .foregroundColor(.gray)
                            .multilineTextAlignment(.center)
                        Text("目前直播源：\(liveStore.activeSource.name)")
                            .font(.caption2)
                            .foregroundColor(.cyan)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.1))
                            .cornerRadius(8)
                    }
                    .frame(maxWidth: 340, minHeight: 240)
                    .padding(24)
                    .background(Color.white.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18)
                            .stroke(Color.white.opacity(0.16), lineWidth: 1)
                    )
                    .cornerRadius(18)
                }

                Button {
                    mode = .vod
                } label: {
                    VStack(spacing: 14) {
                        Image(systemName: "film")
                            .font(.system(size: 48))
                            .foregroundColor(.blue)
                        Text("影視點播")
                            .font(.title2.bold())
                            .foregroundColor(.white)
                        Text("TVBox 影視倉 • 海報牆、搜尋與選集")
                            .font(.caption)
                            .foregroundColor(.gray)
                            .multilineTextAlignment(.center)
                        Text(activeRepoLabel)
                            .font(.caption2)
                            .foregroundColor(.blue)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.1))
                            .cornerRadius(8)
                    }
                    .frame(maxWidth: 340, minHeight: 240)
                    .padding(24)
                    .background(Color.white.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18)
                            .stroke(Color.white.opacity(0.16), lineWidth: 1)
                    )
                    .cornerRadius(18)
                }
            }
            .padding(.horizontal, 32)

            Text("進入後可隨時切換模式或返回此首頁選單")
                .font(.caption)
                .foregroundColor(.gray)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var activeRepoLabel: String {
        if let repo = vodService.repos.first(where: { $0.id == vodService.activeRepoId }) ?? vodService.repos.first {
            return "影視倉：\(repo.name)"
        }
        if let site = vodService.customSites.first {
            return "站點：\(site.name)"
        }
        return "影視倉：點擊設定"
    }
}

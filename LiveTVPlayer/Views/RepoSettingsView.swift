import SwiftUI

struct RepoSettingsView: View {
    @EnvironmentObject var vodService: VodService
    @Environment(\.dismiss) private var dismiss
    let onRepoSelected: (TvBoxRepo) -> Void
    let onCustomSiteAdded: (TvBoxSite) -> Void

    @State private var isRepoMode: Bool = true
    @State private var name: String = ""
    @State private var url: String = ""
    @State private var errorMsg: String?

    var body: some View {
        NavigationStack {
            HStack(spacing: 20) {
                // Left: Saved Repos
                VStack(alignment: .leading, spacing: 10) {
                    Text("已加入的影視倉（點擊載入）")
                        .font(.subheadline.bold())
                        .foregroundColor(.cyan)

                    List {
                        ForEach(vodService.repos) { repo in
                            HStack {
                                Image(systemName: repo.id == vodService.activeRepoId ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(repo.id == vodService.activeRepoId ? .green : .gray)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(repo.name).font(.subheadline.bold())
                                    Text(repo.url).font(.caption2).foregroundColor(.gray).lineLimit(1)
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    vodService.deleteRepo(repo.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                vodService.setActiveRepo(repo.id)
                                onRepoSelected(repo)
                                dismiss()
                            }
                        }
                    }
                    .listStyle(.plain)
                }
                .frame(maxWidth: .infinity)

                Divider()

                // Right: Add Repo or CMS Site
                VStack(alignment: .leading, spacing: 12) {
                    Picker("", selection: $isRepoMode) {
                        Text("TVBox 單倉 / 多倉網址").tag(true)
                        Text("CMS V10 站點").tag(false)
                    }
                    .pickerStyle(.segmented)

                    TextField(isRepoMode ? "名稱（例如：我的影視倉）" : "站點名稱", text: $name)
                        .textFieldStyle(.roundedBorder)

                    TextField(isRepoMode ? "輸入 TVBox JSON 接口網址" : "輸入 CMS API 網址", text: $url)
                        .textFieldStyle(.roundedBorder)
                        .autocapitalization(.none)
                        .keyboardType(.URL)

                    Text("• 支援 TVBox 多倉總表 (urls / storeHouse) 與單倉配置 (lives + sites)\n• 匯入後會自動提取倉內直播源到電視直播模式\n• iPadOS 點播支援標準 CMS JSON (api.php/provide/vod) 接口")
                        .font(.caption2)
                        .foregroundColor(.gray)

                    if let err = errorMsg {
                        Text(err).font(.caption).foregroundColor(.red)
                    }

                    Button("載入並套用") {
                        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") else {
                            errorMsg = "請輸入有效的 http:// 或 https:// 網址"
                            return
                        }
                        if isRepoMode {
                            let repo = vodService.addRepo(name: name, url: trimmed)
                            onRepoSelected(repo)
                        } else {
                            let site = vodService.addCustomSite(name: name, api: trimmed)
                            onCustomSiteAdded(site)
                        }
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)

                    Spacer()
                }
                .frame(maxWidth: .infinity)
            }
            .padding()
            .navigationTitle("TVBox 影視倉設定")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("關閉") { dismiss() }
                }
            }
        }
    }
}

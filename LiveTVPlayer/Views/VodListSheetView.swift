import SwiftUI

struct VodListSheetView: View {
    @EnvironmentObject var vodService: VodService
    @Environment(\.dismiss) private var dismiss

    let isHistoryMode: Bool
    let onSelect: (VodItem, Int, Int) -> Void

    @State private var showClearConfirm: Bool = false

    var body: some View {
        NavigationStack {
            Group {
                if isHistoryMode {
                    if vodService.history.isEmpty {
                        emptyView("目前沒有觀看紀錄")
                    } else {
                        List {
                            ForEach(vodService.history) { h in
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(h.name).font(.headline)
                                        Text("上次觀看：\(h.lastEpisodeName) (\(h.siteKey))")
                                            .font(.caption)
                                            .foregroundColor(.gray)
                                    }
                                    Spacer()
                                    Button(role: .destructive) {
                                        vodService.deleteHistory(h)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.borderless)
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    let item = VodItem(
                                        vodId: h.vodId,
                                        siteKey: h.siteKey,
                                        siteApi: h.siteApi,
                                        siteType: h.siteType,
                                        name: h.name,
                                        pic: h.pic,
                                        remarks: h.remarks
                                    )
                                    dismiss()
                                    onSelect(item, h.lastPlayGroupIndex, h.lastEpisodeIndex)
                                }
                            }
                        }
                        .listStyle(.plain)
                    }
                } else {
                    if vodService.favorites.isEmpty {
                        emptyView("目前沒有收藏影片")
                    } else {
                        List {
                            ForEach(vodService.favorites) { f in
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(f.name).font(.headline)
                                        Text(f.remarks.isEmpty ? f.siteKey : f.remarks)
                                            .font(.caption)
                                            .foregroundColor(.gray)
                                    }
                                    Spacer()
                                    Button(role: .destructive) {
                                        vodService.removeFavorite(f)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.borderless)
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    dismiss()
                                    onSelect(f, 0, 0)
                                }
                            }
                        }
                        .listStyle(.plain)
                    }
                }
            }
            .navigationTitle(isHistoryMode ? "觀看紀錄" : "我的收藏")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if (isHistoryMode && !vodService.history.isEmpty) || (!isHistoryMode && !vodService.favorites.isEmpty) {
                        Button("全部清除", role: .destructive) {
                            showClearConfirm = true
                        }
                        .foregroundColor(.red)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("關閉") { dismiss() }
                }
            }
            .alert("確認清除", isPresented: $showClearConfirm) {
                Button("全部清除", role: .destructive) {
                    if isHistoryMode { vodService.clearHistory() } else { vodService.clearFavorites() }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("確定要清除全部\(isHistoryMode ? "觀看紀錄" : "我的收藏")嗎？")
            }
        }
    }

    private func emptyView(_ msg: String) -> some View {
        VStack {
            Spacer()
            Text(msg).foregroundColor(.gray)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

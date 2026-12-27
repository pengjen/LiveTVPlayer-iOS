import SwiftUI

struct LiveSettingsView: View {
    @EnvironmentObject var store: LiveSourceStore
    @Environment(\.dismiss) private var dismiss
    let onSourceChanged: () -> Void

    @State private var newName: String = ""
    @State private var newUrl: String = ""
    @State private var newContent: String = ""
    @State private var isUrlMode: Bool = true
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            HStack(spacing: 20) {
                // Left: Saved Sources
                VStack(alignment: .leading, spacing: 10) {
                    Text("直播源列表（點擊立即切換）")
                        .font(.subheadline.bold())
                        .foregroundColor(.cyan)

                    List {
                        ForEach(store.sources) { src in
                            HStack {
                                Image(systemName: src.id == store.activeSourceId ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(src.id == store.activeSourceId ? .green : .gray)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(src.name)
                                        .font(.subheadline.bold())
                                    Text(src.isLocalContent ? "本地貼上內容" : src.url)
                                        .font(.caption2)
                                        .foregroundColor(.gray)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if store.sources.count > 1 {
                                    Button(role: .destructive) {
                                        store.deleteSource(src)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                store.selectSource(src)
                                onSourceChanged()
                                dismiss()
                            }
                        }
                    }
                    .listStyle(.plain)

                    HStack {
                        Text("選台自動隱藏：")
                            .font(.caption)
                            .foregroundColor(.gray)
                        Picker("", selection: Binding(
                            get: { store.autoHideSeconds },
                            set: { store.setAutoHideSeconds($0) }
                        )) {
                            Text("3秒").tag(3)
                            Text("5秒").tag(5)
                            Text("8秒").tag(8)
                        }
                        .pickerStyle(.segmented)
                    }
                }
                .frame(maxWidth: .infinity)

                Divider()

                // Right: Add Source
                VStack(alignment: .leading, spacing: 12) {
                    Text("新增直播源")
                        .font(.subheadline.bold())
                        .foregroundColor(.blue)

                    TextField("直播源名稱（例如：我的頻道）", text: $newName)
                        .textFieldStyle(.roundedBorder)

                    Picker("", selection: $isUrlMode) {
                        Text("網址匯入 (URL)").tag(true)
                        Text("貼上內容").tag(false)
                    }
                    .pickerStyle(.segmented)

                    if isUrlMode {
                        TextField("https://... 或 http://...", text: $newUrl)
                            .textFieldStyle(.roundedBorder)
                            .autocapitalization(.none)
                            .keyboardType(.URL)
                    } else {
                        TextEditor(text: $newContent)
                            .frame(height: 120)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.4)))
                    }

                    Text("支援格式：TXT (#genre#)、M3U / M3U8 (#EXTM3U)、JSON、純文字「頻道,網址」")
                        .font(.caption2)
                        .foregroundColor(.gray)

                    if let err = errorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundColor(.red)
                    }

                    Button("新增並切換至此直播源") {
                        addNewSource()
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)

                    Spacer()
                }
                .frame(maxWidth: .infinity)
            }
            .padding()
            .navigationTitle("直播源設定")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("恢復預設源") {
                        store.resetToDefault()
                        onSourceChanged()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("關閉") { dismiss() }
                }
            }
        }
    }

    private func addNewSource() {
        if isUrlMode {
            let trimmed = newUrl.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") else {
                errorMessage = "請輸入有效的 http:// 或 https:// 網址"
                return
            }
            _ = store.addSource(name: newName, url: trimmed)
            onSourceChanged()
            dismiss()
        } else {
            let trimmed = newContent.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !PlaylistParser.parse(trimmed).isEmpty else {
                errorMessage = "無法解析內容，請確認格式為 TXT (#genre#)、M3U 或 JSON"
                return
            }
            _ = store.addSource(name: newName, url: "", customContent: trimmed)
            onSourceChanged()
            dismiss()
        }
    }
}

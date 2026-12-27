# LiveTVPlayer iPadOS / iOS (SwiftUI)

專為 iPad / iPhone 打造的網路直播與 TVBox 影視倉雙模式播放器。

## 打包與安裝到 iPad 的兩種方式

### 方式一：透過 GitHub Actions 雲端打包 `.ipa`（免 Mac）
1. 在 GitHub 建立一個新 Repository，將整個 `LiveTVPlayer-iOS` 資料夾內容推上去。
2. 到 GitHub Repository 的 **Actions** 分頁，執行 **Build Unsigned iPadOS IPA**。
3. 完成後下載產出的 `LiveTVPlayer-unsigned.ipa`。
4. 在 Windows 或 Mac 上使用 **Sideloadly** 或 **AltStore** 透過你的 Apple ID 簽章並安裝到 iPad。

### 方式二：在 Mac 上用 Xcode 直接安裝
1. 安裝 XcodeGen：`brew install xcodegen`
2. 在專案目錄執行：`xcodegen generate`
3. 雙擊開啟 `LiveTVPlayer.xcodeproj`，在 **Signing & Capabilities** 選擇你的 Apple ID Team。
4. 連接 iPad，按下 Run（⌘R）即可安裝。

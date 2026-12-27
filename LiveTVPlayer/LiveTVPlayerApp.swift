import SwiftUI

@main
struct LiveTVPlayerApp: App {
    @StateObject private var liveStore = LiveSourceStore()
    @StateObject private var vodService = VodService()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(liveStore)
                .environmentObject(vodService)
                .preferredColorScheme(.dark)
        }
    }
}

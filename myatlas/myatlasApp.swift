#if os(iOS)
import SwiftUI
import UIKit

@main
struct MyAtlasApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var atlas = AtlasViewModel()
    @StateObject private var locationService = LocationService()
    @StateObject private var voiceService = VoiceRecorderService()
    @StateObject private var networkMonitor = NetworkMonitor()

    init() {
        MapLibreRuntime.configureIfNeeded()
        Self.configureNavigationTitles()
    }

    /// Navigation titles in medium weight, like the rest of the type scale, still sized by Dynamic Type.
    private static func configureNavigationTitles() {
        let bar = UINavigationBar.appearance()
        // 34 and 17 are the large title and headline sizes at the default text size.
        bar.largeTitleTextAttributes = [
            .font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: .systemFont(ofSize: 34, weight: .medium))
        ]
        bar.titleTextAttributes = [
            .font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: .systemFont(ofSize: 17, weight: .medium))
        ]
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(atlas)
                .environmentObject(locationService)
                .environmentObject(voiceService)
                .environmentObject(networkMonitor)
        }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .active:
                locationService.handleReturnToForeground()
            case .inactive, .background:
                atlas.flushPersistence()
                locationService.handleEnterBackground()
            @unknown default:
                break
            }
        }
    }
}
#endif

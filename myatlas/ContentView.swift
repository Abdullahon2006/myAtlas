#if os(iOS)
#if canImport(MyAtlasCore)
import MyAtlasCore
#endif
import SwiftUI

struct RouteFocusRequest: Equatable {
    let token = UUID()
    let routeID: UUID
}

struct PlaceFocusRequest: Equatable {
    let token = UUID()
    let placeID: UUID
}

/// Switches to the Atlas tab and centers the map on a saved place, from anywhere in the app.
struct ShowPlaceOnMapAction {
    var handler: (UUID) -> Void = { _ in }

    func callAsFunction(_ placeID: UUID) {
        handler(placeID)
    }
}

private struct ShowPlaceOnMapKey: EnvironmentKey {
    static let defaultValue = ShowPlaceOnMapAction()
}

extension EnvironmentValues {
    var showPlaceOnMap: ShowPlaceOnMapAction {
        get { self[ShowPlaceOnMapKey.self] }
        set { self[ShowPlaceOnMapKey.self] = newValue }
    }
}

struct RegionFocusRequest: Equatable {
    let token = UUID()
    let bounds: RegionBounds
}

enum AtlasTab: Hashable {
    case atlas
    case history
    case offline
}

struct ContentView: View {
    @EnvironmentObject private var atlas: AtlasViewModel
    @EnvironmentObject private var locationService: LocationService
    @State private var selectedTab: AtlasTab = .atlas
    @State private var focusedRoute: RouteFocusRequest?
    @State private var focusedRegion: RegionFocusRequest?
    @State private var focusedPlace: PlaceFocusRequest?
    @State private var historyPath: [UUID] = []
    @State private var isShowingRecoveryAlert = false

    var body: some View {
        TabView(selection: $selectedTab) {
            AtlasHomeView(
                selectedTab: $selectedTab,
                focusedRoute: $focusedRoute,
                focusedRegion: $focusedRegion,
                focusedPlace: $focusedPlace
            )
                .tabItem {
                    Label("Atlas", systemImage: "map")
                }
                .tag(AtlasTab.atlas)

            HistoryView(selectedTab: $selectedTab, focusedRoute: $focusedRoute, path: $historyPath)
                .tabItem {
                    Label("History", systemImage: "clock.arrow.circlepath")
                }
                .tag(AtlasTab.history)

            OfflineVaultView(selectedTab: $selectedTab, focusedRegion: $focusedRegion)
                .tabItem {
                    Label("Offline", systemImage: "arrow.down.circle")
                }
                .tag(AtlasTab.offline)
        }
        .tint(Color.atlasClay)
        .environment(\.showPlaceOnMap, ShowPlaceOnMapAction { placeID in
            focusedPlace = PlaceFocusRequest(placeID: placeID)
            selectedTab = .atlas
            // Pop a place detail pushed from History, so returning there shows the list.
            historyPath = []
        })
        .sensoryFeedback(.success, trigger: atlas.lastSaveFeedbackID)
        .onAppear {
            if atlas.recoveryWarning != nil {
                isShowingRecoveryAlert = true
            }
        }
        .alert("Atlas data notice", isPresented: $isShowingRecoveryAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(atlas.recoveryWarning ?? "")
        }
        .alert(
            "Couldn't finish that",
            isPresented: Binding(
                get: { atlas.bannerErrorMessage != nil },
                set: { if !$0 { atlas.bannerErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                atlas.bannerErrorMessage = nil
            }
        } message: {
            Text(atlas.bannerErrorMessage ?? "")
        }
        .alert(
            "Walk recovered",
            isPresented: Binding(
                get: { locationService.recoveredWalkNotice != nil },
                set: { if !$0 { locationService.recoveredWalkNotice = nil } }
            )
        ) {
            Button("View on Atlas") {
                selectedTab = .atlas
                locationService.recoveredWalkNotice = nil
            }
        } message: {
            Text(locationService.recoveredWalkNotice ?? "")
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(AtlasViewModel())
        .environmentObject(LocationService())
        .environmentObject(VoiceRecorderService())
        .environmentObject(NetworkMonitor())
}
#endif

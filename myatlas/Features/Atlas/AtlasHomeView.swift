#if os(iOS)
import MapKit
#if canImport(MyAtlasCore)
import MyAtlasCore
#endif
import SwiftUI
import UIKit

struct AtlasHomeView: View {
    @EnvironmentObject private var atlas: AtlasViewModel
    @EnvironmentObject private var locationService: LocationService
    @EnvironmentObject private var networkMonitor: NetworkMonitor
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @Binding var selectedTab: AtlasTab
    @Binding var focusedRoute: RouteFocusRequest?
    @Binding var focusedRegion: RegionFocusRequest?
    @Binding var focusedPlace: PlaceFocusRequest?

    @AppStorage("atlas.mapStyle") private var selectedMapStyleRaw = AtlasMapStyle.auto.rawValue
    private var selectedMapStyle: AtlasMapStyle {
        AtlasMapStyle(rawValue: selectedMapStyleRaw) ?? .auto
    }

    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 41.0256, longitude: 28.9741),
            span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.16)
        )
    )
    @State private var cameraRequest = MapCameraRequest(
        region: MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 41.0256, longitude: 28.9741),
            span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.16)
        ),
        animated: false
    )
    @State private var visibleRegion: MKCoordinateRegion?
    @State private var hasInitializedCamera = false
    @State private var selectedPlaceID: UUID?
    @State private var activeCategoryFilter: PlaceCategory?
    @State private var mapHeading: CLLocationDirection = 0
    @State private var mapPitch: CGFloat = 0
    @State private var resetCompassToken = UUID()
    @State private var mapLoadError: String?
    @State private var followUserWhileWalking = true
    @State private var lastSatelliteCameraDistance: CLLocationDistance = 12_000
    @State private var isShowingRegionSheet = false
    @State private var isShowingPlaceSheet = false
    @State private var isShowingFinishRouteSheet = false
    @State private var isShowingDiscardRouteConfirm = false
    @State private var placeCoordinateForSheet: Coordinate?
    @State private var isDeckExpanded = false
    @State private var navigatedPlaceID: UUID?
    @State private var routeNoticeMessage: String?
    @State private var placeToEdit: Place?
    @State private var placeToDelete: Place?

    private static let overlayEdgePadding = UIEdgeInsets(top: 140, left: 28, bottom: 136, right: 28)

    private var filteredPlaces: [Place] {
        atlas.recentPlaces.filter { place in
            guard let activeCategoryFilter else { return true }
            return place.category == activeCategoryFilter
        }
    }

    /// Your regions, or two Istanbul packs to start with when none are saved yet.
    private var deckRegions: [AtlasRegion] {
        if atlas.regions.isEmpty {
            return AtlasCatalog.regions.filter {
                $0.slug == "tr-istanbul-core" || $0.slug == "tr-istanbul-metro"
            }
        }
        return Array(atlas.regions.prefix(3))
    }

    private var selectedPlace: Place? {
        guard let selectedPlaceID else { return nil }
        return atlas.places.first { $0.id == selectedPlaceID }
    }

    private var activeFocusedRoute: TravelRoute? {
        guard let routeID = focusedRoute?.routeID else { return nil }
        return atlas.routes.first { $0.id == routeID }
    }

    private var activeOfflineRegion: AtlasRegion? {
        guard let center = visibleRegion?.center else { return nil }
        return atlas.containingDownloadedRegion(
            for: Coordinate(latitude: center.latitude, longitude: center.longitude)
        )
    }

    private var isCompassVisible: Bool {
        abs(mapHeading) > 0.5 || mapPitch > 1.0
    }

    private var activeDownloadAverageProgress: Double {
        let fractions = atlas.activeDownloadProgress.values.map(\.fraction)
        guard !fractions.isEmpty else { return 0.08 }
        let average = fractions.reduce(0, +) / Double(fractions.count)
        return max(0.05, min(1.0, average))
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                interactiveMap
                    .ignoresSafeArea(edges: .top)

                VStack(spacing: 8) {
                    // Chrome floating over the map stops growing at the largest standard size,
                    // as system map controls do, so the map stays visible at accessibility sizes.
                    Group {
                        topFloatingBar
                        categoryFilterStrip
                    }
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)

                    if isCompassVisible {
                        HStack {
                            Spacer()
                            AtlasCompassButton(heading: mapHeading, pitch: mapPitch) {
                                resetCompass()
                            }
                        }
                        .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
                    }

                    Spacer()

                    Group {
                        if selectedMapStyle == .satellite && networkMonitor.isOffline {
                            satelliteOfflineBanner
                        } else if mapLoadError != nil
                            && networkMonitor.isOffline
                            && atlas.downloadedRegions.isEmpty
                            && selectedMapStyle.isVectorOfflineCapable {
                            noOfflineMapBanner
                        }

                        if locationService.isRecordingRoute {
                            routeRecordingHUD
                        } else if let selectedPlace {
                            selectedPlaceCard(selectedPlace)
                        } else if let route = activeFocusedRoute {
                            focusedRouteCard(route)
                        }

                        bottomDeck
                    }
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                }
                .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: isCompassVisible)
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 12)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $navigatedPlaceID) { placeID in
                PlaceDetailView(placeID: placeID)
            }
            .sheet(isPresented: $isShowingRegionSheet) {
                RegionDownloadSheet(currentViewport: visibleRegion) { bounds in
                    moveCamera(
                        to: MKCoordinateRegion(
                            center: CLLocationCoordinate2D(latitude: bounds.centerLatitude, longitude: bounds.centerLongitude),
                            span: MKCoordinateSpan(latitudeDelta: bounds.latitudeDelta, longitudeDelta: bounds.longitudeDelta)
                        ),
                        edgePadding: Self.overlayEdgePadding
                    )
                }
                .presentationDetents([.medium, .large])
                // Opaque, so text keeps its contrast instead of sitting on glass over the map.
                .presentationBackground(Color.atlasCanvas)
            }
            .sheet(isPresented: $isShowingPlaceSheet) {
                AddPlaceSheet(initialCoordinate: placeCoordinateForSheet)
                    .presentationDetents([.large])
            }
            .sheet(isPresented: $isShowingFinishRouteSheet) {
                FinishRouteSheet(
                    defaultTitle: locationService.activeRouteTitle,
                    distanceMeters: locationService.recordedDistanceMeters,
                    durationSeconds: locationService.elapsedRecordingSeconds,
                    pointCount: locationService.recordedPoints.count
                ) { customTitle, note in
                    if let savedRoute = locationService.stopRouteRecording(customTitle: customTitle, note: note) {
                        atlas.add(route: savedRoute)
                        focusedRoute = RouteFocusRequest(routeID: savedRoute.id)
                    } else {
                        routeNoticeMessage = "No GPS points were recorded, so there is no walk to save."
                    }
                }
                .presentationDetents([.medium])
                .presentationBackground(Color.atlasCanvas)
            }
            .placeManagement(placeToEdit: $placeToEdit, placeToDelete: $placeToDelete) { deleted in
                if selectedPlaceID == deleted.id {
                    selectedPlaceID = nil
                }
            }
            .confirmationDialog("Discard this walk?", isPresented: $isShowingDiscardRouteConfirm, titleVisibility: .visible) {
                Button("Discard walk", role: .destructive) {
                    locationService.discardRouteRecording()
                }
                Button("Keep recording", role: .cancel) {}
            } message: {
                Text("The GPS points recorded on this walk will be deleted.")
            }
            .alert(
                "Walk recording",
                isPresented: Binding(
                    get: { routeNoticeMessage != nil },
                    set: { if !$0 { routeNoticeMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) { routeNoticeMessage = nil }
            } message: {
                Text(routeNoticeMessage ?? "")
            }
            .onChange(of: selectedPlaceID) { _, newValue in
                if newValue != nil && isDeckExpanded {
                    isDeckExpanded = false
                }
            }
            .onChange(of: networkMonitor.isConnected) { _, isConnected in
                if isConnected {
                    mapLoadError = nil
                }
            }
            .onChange(of: atlas.downloadedRegions.count) { _, count in
                if count > 0 {
                    mapLoadError = nil
                }
            }
            .onChange(of: locationService.currentCoordinate) { _, newCoordinate in
                guard locationService.isRecordingRoute,
                      !locationService.isRoutePaused,
                      followUserWhileWalking,
                      let coord = newCoordinate else {
                    return
                }
                recenterOnWalkingCoordinate(coord)
            }
            .onChange(of: focusedRoute) { _, request in
                if let routeID = request?.routeID,
                   let route = atlas.routes.first(where: { $0.id == routeID }) {
                    // Clear the deck and any pin card so the whole route is in view.
                    isDeckExpanded = false
                    selectedPlaceID = nil
                    focusMap(on: route)
                }
            }
            .onChange(of: focusedPlace) { _, request in
                if let placeID = request?.placeID {
                    focus(onPlaceID: placeID)
                }
            }
            .onChange(of: focusedRegion) { _, request in
                if let bounds = request?.bounds {
                    selectedPlaceID = nil
                    isDeckExpanded = false
                    moveCamera(
                        to: MKCoordinateRegion(
                            center: CLLocationCoordinate2D(latitude: bounds.centerLatitude, longitude: bounds.centerLongitude),
                            span: MKCoordinateSpan(latitudeDelta: bounds.latitudeDelta, longitudeDelta: bounds.longitudeDelta)
                        ),
                        edgePadding: Self.overlayEdgePadding
                    )
                }
            }
            .onAppear {
                if let placeID = focusedPlace?.placeID {
                    focus(onPlaceID: placeID)
                } else if let bounds = focusedRegion?.bounds {
                    moveCamera(
                        to: MKCoordinateRegion(
                            center: CLLocationCoordinate2D(latitude: bounds.centerLatitude, longitude: bounds.centerLongitude),
                            span: MKCoordinateSpan(latitudeDelta: bounds.latitudeDelta, longitudeDelta: bounds.longitudeDelta)
                        ),
                        edgePadding: Self.overlayEdgePadding
                    )
                } else if let routeID = focusedRoute?.routeID,
                   let route = atlas.routes.first(where: { $0.id == routeID }) {
                    focusMap(on: route)
                } else if !hasInitializedCamera {
                    hasInitializedCamera = true
                    if let firstPlace = atlas.recentPlaces.first, selectedPlaceID == nil {
                        moveCamera(
                            to: MKCoordinateRegion(
                                center: CLLocationCoordinate2D(latitude: firstPlace.latitude, longitude: firstPlace.longitude),
                                span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.10)
                            ),
                            animated: false
                        )
                    }
                }
            }
        }
    }

    // MARK: - Interactive Map

    @ViewBuilder
    private var interactiveMap: some View {
        if selectedMapStyle.isVectorOfflineCapable {
            MapLibreAtlasMapView(
                cameraRequest: cameraRequest,
                places: filteredPlaces,
                downloadedRegions: atlas.downloadedRegions,
                routes: atlas.sortedRoutes,
                liveRoutePoints: locationService.recordedPoints,
                focusedRouteID: focusedRoute?.routeID,
                isLocationAuthorized: locationService.isAuthorized,
                styleURL: selectedMapStyle.resolvedStyleURL(for: colorScheme),
                resetCompassToken: resetCompassToken,
                selectedPlaceID: $selectedPlaceID,
                visibleRegion: $visibleRegion,
                mapHeading: $mapHeading,
                mapPitch: $mapPitch,
                onLongPressCoordinate: { coord in
                    placeCoordinateForSheet = coord
                    isShowingPlaceSheet = true
                },
                onTapEmptyMap: {
                    selectedPlaceID = nil
                    if isDeckExpanded {
                        isDeckExpanded = false
                    }
                },
                onMapLoadError: { mapLoadError = $0 }
            )
        } else {
            Map(position: $cameraPosition, selection: $selectedPlaceID) {
                UserAnnotation()

                ForEach(atlas.downloadedRegions) { region in
                    if let bounds = region.bounds {
                        MapPolygon(coordinates: Self.polygonCoordinates(for: bounds))
                            .foregroundStyle(Color.atlasMoss.opacity(0.08))
                            .stroke(Color.atlasMoss.opacity(0.45), lineWidth: 1.5)
                    }
                }

                ForEach(atlas.sortedRoutes) { route in
                    let coords = route.points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
                    if coords.count > 1 {
                        let isFocused = focusedRoute?.routeID == route.id
                        MapPolyline(coordinates: coords)
                            .stroke(
                                isFocused ? Color.atlasAmber : Color.atlasClay.opacity(0.85),
                                style: StrokeStyle(lineWidth: isFocused ? 5 : 3.5, lineCap: .round, lineJoin: .round)
                            )
                    }
                }

                if locationService.recordedPoints.count > 1 {
                    let liveCoords = locationService.recordedPoints.map {
                        CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
                    }
                    MapPolyline(coordinates: liveCoords)
                        .stroke(Color.atlasAmber, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
                }

                ForEach(filteredPlaces) { place in
                    Annotation(place.name, coordinate: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)) {
                        PlaceMapPin(place: place, isSelected: selectedPlaceID == place.id, reduceMotion: reduceMotion)
                    }
                    .tag(place.id)
                }
            }
            .mapStyle(.hybrid(elevation: .realistic))
            .mapControls {}
            .onMapCameraChange(frequency: .continuous) { context in
                visibleRegion = context.region
                mapHeading = context.camera.heading
                mapPitch = CGFloat(context.camera.pitch)
                lastSatelliteCameraDistance = context.camera.distance
            }
        }
    }

    // MARK: - Floating Chrome

    private var topFloatingBar: some View {
        AdaptiveStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("myatlas")
                    .font(.atlasDisplay)
                    .foregroundStyle(Color.atlasInk)
                HStack(spacing: 6) {
                    if networkMonitor.isOffline {
                        Circle()
                            .fill(atlas.downloadedRegions.isEmpty ? Color.atlasAmber : Color.atlasMoss)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                        Text("Offline")
                            .font(.badge)
                            .foregroundStyle(Color.atlasInk)
                        Text(activeOfflineRegion?.name ?? "\(atlas.downloadedRegions.count) region\(atlas.downloadedRegions.count == 1 ? "" : "s")")
                            .font(.figure)
                            .foregroundStyle(.secondary)
                            .truncationMode(.tail)
                    } else {
                        Circle()
                            .fill(atlas.downloadedRegions.isEmpty ? Color.secondary : Color.atlasMoss)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                        Text("Offline atlas")
                            .font(.badge)
                            .foregroundStyle(.secondary)
                        Text("\(atlas.downloadedRegions.count) region\(atlas.downloadedRegions.count == 1 ? "" : "s")")
                            .font(.figure)
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .floatingChrome(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(topStatusAccessibilityLabel)

            Spacer(minLength: 4)

            HStack(spacing: 8) {
                Menu {
                    Section("Vector maps (Offline)") {
                        ForEach(AtlasMapStyle.allCases.filter(\.isVectorOfflineCapable)) { style in
                            Button {
                                selectMapStyle(style)
                            } label: {
                                Label(
                                    style.displayName,
                                    systemImage: style == selectedMapStyle ? "checkmark" : style.systemImage
                                )
                            }
                        }
                    }

                    Section("Imagery") {
                        Button {
                            selectMapStyle(.satellite)
                        } label: {
                            Label(
                                "Satellite (Online only)",
                                systemImage: selectedMapStyle == .satellite ? "checkmark" : AtlasMapStyle.satellite.systemImage
                            )
                        }
                    }
                } label: {
                    Image(systemName: selectedMapStyle == .satellite ? "globe.europe.africa" : "map")
                        .font(.symbol)
                        .foregroundStyle(Color.atlasInk)
                        .frame(width: 44, height: 44)
                        .floatingChrome(in: Circle(), interactive: true)
                }
                .plainMenuLabel()
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityLabel("Map style")

                Button {
                    Task {
                        if let coord = await locationService.requestCurrentCoordinate() {
                            moveCamera(
                                to: MKCoordinateRegion(
                                    center: CLLocationCoordinate2D(latitude: coord.latitude, longitude: coord.longitude),
                                    span: MKCoordinateSpan(latitudeDelta: 0.03, longitudeDelta: 0.03)
                                )
                            )
                        }
                    }
                } label: {
                    Image(systemName: locationService.isRequestingLocation ? "location.fill" : "location")
                        .font(.symbol)
                        .foregroundStyle(Color.atlasInk)
                        .frame(width: 44, height: 44)
                        .floatingChrome(in: Circle(), interactive: true)
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityLabel("Center map on my location")

                Button {
                    isShowingRegionSheet = true
                } label: {
                    ZStack {
                        Image(systemName: "arrow.down.circle")
                            .font(.symbol)
                            .foregroundStyle(atlas.hasActiveDownloads ? Color.atlasClay : Color.atlasInk)
                        if atlas.hasActiveDownloads {
                            Circle()
                                .trim(from: 0, to: activeDownloadAverageProgress)
                                .stroke(Color.atlasClay, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .padding(3)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .floatingChrome(in: Circle(), interactive: true)
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityLabel(atlas.hasActiveDownloads ? "Downloading map region" : "Download map region")
            }
            .layoutPriority(1)
        }
    }

    private var topStatusAccessibilityLabel: String {
        let regionSummary = "\(atlas.downloadedRegions.count) \(atlas.downloadedRegions.count == 1 ? "region" : "regions") ready"
        if networkMonitor.isOffline {
            if let activeOfflineRegion {
                return "myatlas, Offline, \(activeOfflineRegion.name)"
            }
            return "myatlas, Offline, \(regionSummary)"
        }
        return "myatlas, Offline atlas, \(regionSummary)"
    }

    private var satelliteOfflineBanner: some View {
        HStack(spacing: 12) {
            Label("Satellite needs internet", systemImage: "wifi.slash")
                .font(.badge)
                .foregroundStyle(Color.atlasInk)
            Spacer(minLength: 4)
            Button("Use offline map") {
                selectMapStyle(.auto)
            }
            .buttonStyle(.quiet)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .floatingChrome(in: Capsule())
    }

    private var noOfflineMapBanner: some View {
        HStack(spacing: 12) {
            Label("No offline map downloaded yet", systemImage: "arrow.down.circle")
                .font(.badge)
                .foregroundStyle(Color.atlasInk)
            Spacer(minLength: 4)
            Button("Offline maps") {
                isShowingRegionSheet = true
            }
            .buttonStyle(.quiet)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .floatingChrome(in: Capsule())
    }

    private var categoryFilterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(title: "All", systemImage: "globe", count: atlas.places.count, isSelected: activeCategoryFilter == nil) {
                    activeCategoryFilter = nil
                }
                ForEach(PlaceCategory.allCases) { category in
                    filterChip(
                        title: category.displayName,
                        systemImage: category.systemImage,
                        isSelected: activeCategoryFilter == category
                    ) {
                        activeCategoryFilter = (activeCategoryFilter == category) ? nil : category
                    }
                }
            }
            .padding(.horizontal, 2)
        }
        // Let chips run to the screen edge while scrolling instead of cutting off at the margin.
        .scrollClipDisabled()
    }

    private func filterChip(
        title: String,
        systemImage: String,
        count: Int? = nil,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.symbolCompact)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.badge)
                if let count {
                    Text("\(count)")
                        .font(.figure)
                        .opacity(0.7)
                }
            }
            .lineLimit(1)
            .foregroundStyle(isSelected ? Color.atlasSelectedForeground : Color.atlasInk)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background {
                if isSelected {
                    Capsule().fill(Color.atlasSelectedBackground)
                } else {
                    Capsule().fill(Color.atlasSurface.opacity(0.92))
                }
            }
            .overlay(Capsule().strokeBorder(Color.atlasHairline, lineWidth: isSelected ? 0 : 1))
            .frame(minHeight: 44)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(count.map { "\($0) places" } ?? "")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    // MARK: - Route Recording HUD

    private var routeRecordingHUD: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    recordingStatus
                    Spacer(minLength: 8)
                    recordingDuration
                }
                VStack(alignment: .leading, spacing: 4) {
                    recordingStatus
                    recordingDuration
                }
            }

            Text(liveRecordingStatsLine)
                .font(.figure)
                .foregroundStyle(.secondary)

            // One row when it fits; otherwise Finish drops to its own line, then everything stacks.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    recordingControls
                    Spacer(minLength: 8)
                    finishWalkButton
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) { recordingControls }
                    finishWalkButton
                }
                VStack(alignment: .leading, spacing: 8) {
                    recordingControls
                    finishWalkButton
                }
            }
        }
        .padding(12)
        .cardSurface(cornerRadius: 20)
    }

    private var liveRecordingStatsLine: String {
        var parts = [
            DistanceFormatting.string(forMeters: locationService.recordedDistanceMeters)
        ]
        if locationService.recordedDistanceMeters >= 50 && locationService.elapsedRecordingSeconds >= 10 {
            let pace = locationService.elapsedRecordingSeconds / (locationService.recordedDistanceMeters / 1000.0)
            parts.append(DistanceFormatting.paceString(secondsPerKm: pace))
        }
        parts.append("\(locationService.recordedPoints.count) GPS point\(locationService.recordedPoints.count == 1 ? "" : "s")")
        return parts.joined(separator: " · ")
    }

    private var recordingStatus: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Circle()
                    .fill(locationService.isRoutePaused ? Color.secondary : Color.atlasClay)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(locationService.isRoutePaused ? "Walk paused" : "Recording walk")
                    .font(.rowTitle)
                    .foregroundStyle(Color.atlasInk)
            }
            if locationService.isBackgroundTrackingActive && !locationService.isRoutePaused {
                Text("Continues in background")
                    .font(.note)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var recordingDuration: some View {
        Text(VoiceRecorderService.formattedDuration(locationService.elapsedRecordingSeconds))
            .font(.figure)
            .foregroundStyle(Color.atlasInk)
    }

    @ViewBuilder
    private var recordingControls: some View {
        Button {
            if locationService.isRoutePaused {
                locationService.resumeRouteRecording()
            } else {
                locationService.pauseRouteRecording()
            }
        } label: {
            Label(locationService.isRoutePaused ? "Resume" : "Pause", systemImage: locationService.isRoutePaused ? "play" : "pause")
        }
        .buttonStyle(.quiet)

        Button {
            followUserWhileWalking.toggle()
            if followUserWhileWalking, let coord = locationService.currentCoordinate {
                recenterOnWalkingCoordinate(coord)
            }
        } label: {
            Label("Follow", systemImage: followUserWhileWalking ? "location.fill" : "location")
                .foregroundStyle(followUserWhileWalking ? Color.atlasClay : Color.atlasInk)
        }
        .buttonStyle(.quiet)
        .accessibilityLabel(followUserWhileWalking ? "Stop following walk" : "Follow walk")
        .accessibilityAddTraits(followUserWhileWalking ? [.isSelected] : [])

        Button {
            placeCoordinateForSheet = locationService.currentCoordinate
            isShowingPlaceSheet = true
        } label: {
            Label("Pin here", systemImage: "mappin.and.ellipse")
        }
        .buttonStyle(.quiet)

        Button(role: .destructive) {
            isShowingDiscardRouteConfirm = true
        } label: {
            Image(systemName: "trash")
        }
        .buttonStyle(.quiet)
        .accessibilityLabel("Discard walk")
    }

    private var finishWalkButton: some View {
        Button {
            isShowingFinishRouteSheet = true
        } label: {
            Text("Finish")
                .font(.badge.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(minHeight: 32)
                .background(Color.atlasPrimaryButton, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Selected Pin Preview

    private func selectedPlaceCard(_ place: Place) -> some View {
        let firstPhoto = atlas.attachments(for: place.id).first { $0.kind == .photo }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                if let firstPhoto {
                    AttachmentThumbnailView(attachment: firstPhoto, cornerRadius: 8)
                        .frame(width: 56, height: 56)
                }
                VStack(alignment: .leading, spacing: 4) {
                    CategoryBadge(category: place.category)
                    Text(place.name)
                        .font(.rowTitle)
                        .foregroundStyle(Color.atlasInk)
                    Text(place.subtitle)
                        .font(.rowSubtitle)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button {
                    selectedPlaceID = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.symbol)
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close place preview")
            }

            if let note = place.note, !note.isEmpty {
                Text(note)
                    .font(.rowSubtitle)
                    .foregroundStyle(Color.atlasInk)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
            }

            // One row when it fits; at large text sizes View details drops below the glyph buttons.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    attachmentsLabel(for: place)
                    Spacer(minLength: 0)
                    previewCardControls(for: place)
                    viewDetailsButton(for: place)
                }
                VStack(alignment: .leading, spacing: 4) {
                    attachmentsLabel(for: place)
                    previewCardControls(for: place)
                    viewDetailsButton(for: place)
                }
            }
        }
        .padding(12)
        .cardSurface(cornerRadius: 20)
    }

    @ViewBuilder
    private func attachmentsLabel(for place: Place) -> some View {
        if place.attachmentCount > 0 {
            Label("\(place.attachmentCount) attachment\(place.attachmentCount == 1 ? "" : "s")", systemImage: "paperclip")
                .font(.note)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func previewCardControls(for place: Place) -> some View {
        HStack(spacing: 4) {
            Button {
                atlas.toggleFavorite(for: place)
            } label: {
                Image(systemName: place.isFavorite ? "star.fill" : "star")
                    .font(.symbol)
                    .foregroundStyle(place.isFavorite ? Color.atlasAmber : Color.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(place.isFavorite ? "Remove from favorites" : "Add to favorites")

            Menu {
                PlaceActionButtons(
                    place: place,
                    includesShowOnMap: false,
                    onEdit: { placeToEdit = place },
                    onDelete: { placeToDelete = place }
                )
            } label: {
                MoreMenuLabel()
            }
            .plainMenuLabel()
            .accessibilityLabel("More actions for \(place.name)")
        }
    }

    private func viewDetailsButton(for place: Place) -> some View {
        Button {
            navigatedPlaceID = place.id
        } label: {
            HStack(spacing: 4) {
                Text("View details")
                    .font(.badge)
                Image(systemName: "chevron.right")
                    .font(.symbolCompact)
                    .accessibilityHidden(true)
            }
            .lineLimit(1)
            .foregroundStyle(Color.atlasSelectedForeground)
            .padding(.horizontal, 16)
            .frame(minHeight: 32)
            .background(Color.atlasSelectedBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Focused Route Preview

    private func focusedRouteCard(_ route: TravelRoute) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                IconTile(systemImage: "figure.walk")
                VStack(alignment: .leading, spacing: 2) {
                    Text(route.title)
                        .font(.rowTitle)
                        .foregroundStyle(Color.atlasInk)
                    Text(focusedRouteMetricsLine(for: route))
                        .font(.figure)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button {
                    focusedRoute = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.symbol)
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close route preview")
            }

            if let note = route.note, !note.isEmpty {
                Text(note)
                    .font(.rowSubtitle)
                    .foregroundStyle(Color.atlasInk)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
            }
        }
        .padding(12)
        .cardSurface(cornerRadius: 20)
    }

    private func focusedRouteMetricsLine(for route: TravelRoute) -> String {
        var parts = [
            DistanceFormatting.string(forMeters: route.totalDistanceMeters),
            VoiceRecorderService.formattedDuration(route.duration)
        ]
        if let pace = route.averagePaceSecondsPerKm {
            parts.append(DistanceFormatting.paceString(secondsPerKm: pace))
        }
        if route.elevationGainMeters >= 5 {
            parts.append(DistanceFormatting.elevationString(meters: route.elevationGainMeters))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Bottom Deck

    /// Explore, Walk and Save place. One row when it fits; at large text sizes Save place
    /// drops to its own line, then everything stacks, without a spacer stretching vertically.
    private var bottomActionRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                exploreButton
                Spacer(minLength: 4)
                walkButton
                savePlaceButton
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    exploreButton
                    Spacer(minLength: 4)
                    walkButton
                }
                savePlaceButton
            }
            VStack(alignment: .leading, spacing: 8) {
                exploreButton
                walkButton
                savePlaceButton
            }
        }
    }

    private var exploreButton: some View {
        Button {
            if reduceMotion {
                isDeckExpanded.toggle()
            } else {
                withAnimation(.smooth(duration: 0.22)) {
                    isDeckExpanded.toggle()
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isDeckExpanded ? "chevron.down" : "chevron.up")
                    .font(.symbolCompact)
                Text(isDeckExpanded ? "Hide" : "Explore")
                    .font(.badge)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(Color.atlasInk)
            .padding(.horizontal, 16)
            .frame(minHeight: 40)
            .floatingChrome(in: RoundedRectangle(cornerRadius: 12, style: .continuous), interactive: true)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isDeckExpanded ? "Hide places and regions" : "Show places and regions")
    }

    @ViewBuilder
    private var walkButton: some View {
        if !locationService.isRecordingRoute {
            Button {
                _ = locationService.startRouteRecording()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "figure.walk")
                        .font(.symbolCompact)
                    Text("Walk")
                        .font(.badge)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(Color.atlasInk)
                .padding(.horizontal, 16)
                .frame(minHeight: 40)
                .floatingChrome(in: RoundedRectangle(cornerRadius: 12, style: .continuous), interactive: true)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Record walk")
        }
    }

    /// Hidden while a walk records: Pin here covers it, and Finish is that screen's primary action.
    @ViewBuilder
    private var savePlaceButton: some View {
        if !locationService.isRecordingRoute {
            Button {
                placeCoordinateForSheet = visibleRegion.map {
                    Coordinate(latitude: $0.center.latitude, longitude: $0.center.longitude)
                } ?? locationService.currentCoordinate
                isShowingPlaceSheet = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(.symbolCompact)
                    Text("Save place")
                        .font(.badge.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(minHeight: 40)
                .background(Color.atlasPrimaryButton, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("save-place-button")
        }
    }

    @ViewBuilder
    private var bottomDeck: some View {
        if isDeckExpanded {
            // Scrolls only when the content is taller than the room left, as at accessibility sizes.
            ViewThatFits(in: .vertical) {
                deckContent
                ScrollView { deckContent }
                    .scrollBounceBehavior(.basedOnSize)
            }
            .padding(12)
            .cardSurface(cornerRadius: 20)
        } else {
            bottomActionRow
        }
    }

    private var deckContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            bottomActionRow

            Divider()

            SectionHeading(title: "Offline regions", actionTitle: atlas.regions.isEmpty ? "All regions" : "Manage") {
                if atlas.regions.isEmpty {
                    isShowingRegionSheet = true
                } else {
                    selectedTab = .offline
                }
            }

            VStack(spacing: 4) {
                ForEach(deckRegions) { region in
                    CompactRegionRow(region: region) {
                        if let bounds = region.bounds {
                            moveCamera(
                                to: MKCoordinateRegion(
                                    center: CLLocationCoordinate2D(latitude: bounds.centerLatitude, longitude: bounds.centerLongitude),
                                    span: MKCoordinateSpan(latitudeDelta: bounds.latitudeDelta, longitudeDelta: bounds.longitudeDelta)
                                ),
                                edgePadding: Self.overlayEdgePadding
                            )
                        }
                    }
                }
            }

            SectionHeading(title: "Recent places", actionTitle: "See all") {
                selectedTab = .history
            }

            if filteredPlaces.isEmpty {
                HStack {
                    Text("No places in this category")
                        .font(.rowSubtitle)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if activeCategoryFilter != nil {
                        Button("Clear filter") {
                            activeCategoryFilter = nil
                        }
                        .font(.badge)
                        .frame(minHeight: 44)
                    }
                }
            } else {
                VStack(spacing: 4) {
                    ForEach(filteredPlaces.prefix(2)) { place in
                        let firstPhoto = atlas.attachments(for: place.id).first { $0.kind == .photo }
                        Button {
                            navigatedPlaceID = place.id
                        } label: {
                            CompactPlaceRow(place: place, previewPhoto: firstPhoto)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            PlaceActionButtons(
                                place: place,
                                onEdit: { placeToEdit = place },
                                onDelete: { placeToDelete = place }
                            )
                        }
                    }
                }
            }
        }
    }

    // MARK: - Camera Helpers

    private func selectMapStyle(_ newStyle: AtlasMapStyle) {
        let previousStyle = selectedMapStyle
        guard previousStyle != newStyle else { return }
        if newStyle == .satellite {
            if let visibleRegion {
                cameraPosition = .region(visibleRegion)
            }
            mapHeading = 0
            mapPitch = 0
            mapLoadError = nil
        } else if previousStyle == .satellite {
            if let visibleRegion {
                cameraRequest = MapCameraRequest(region: visibleRegion, animated: false)
            }
            mapHeading = 0
            mapPitch = 0
        }
        selectedMapStyleRaw = newStyle.rawValue
    }

    private func resetCompass() {
        resetCompassToken = UUID()
        if reduceMotion {
            mapHeading = 0
            mapPitch = 0
        }
        if selectedMapStyle == .satellite {
            let center = visibleRegion?.center
                ?? CLLocationCoordinate2D(latitude: cameraRequest.centerLatitude, longitude: cameraRequest.centerLongitude)
            let camera = MapCamera(
                centerCoordinate: center,
                distance: max(200, lastSatelliteCameraDistance),
                heading: 0,
                pitch: 0
            )
            if reduceMotion {
                cameraPosition = .camera(camera)
            } else {
                withAnimation(.smooth(duration: 0.3)) {
                    cameraPosition = .camera(camera)
                }
            }
        }
    }

    private static func polygonCoordinates(for bounds: RegionBounds) -> [CLLocationCoordinate2D] {
        let halfLat = abs(bounds.latitudeDelta) / 2.0
        let halfLon = abs(bounds.longitudeDelta) / 2.0
        let south = max(-85.0, bounds.centerLatitude - halfLat)
        let north = min(85.0, bounds.centerLatitude + halfLat)
        let west = max(-180.0, bounds.centerLongitude - halfLon)
        let east = min(180.0, bounds.centerLongitude + halfLon)
        return [
            CLLocationCoordinate2D(latitude: south, longitude: west),
            CLLocationCoordinate2D(latitude: north, longitude: west),
            CLLocationCoordinate2D(latitude: north, longitude: east),
            CLLocationCoordinate2D(latitude: south, longitude: east)
        ]
    }

    private func recenterOnWalkingCoordinate(_ coord: Coordinate) {
        let currentSpan = visibleRegion?.span
        let latDelta = currentSpan.map { min(max($0.latitudeDelta, 0.002), 0.05) } ?? 0.008
        let lonDelta = currentSpan.map { min(max($0.longitudeDelta, 0.002), 0.05) } ?? 0.008
        moveCamera(
            to: MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: coord.latitude, longitude: coord.longitude),
                span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
            ),
            animated: true
        )
    }

    private func moveCamera(
        to region: MKCoordinateRegion,
        animated: Bool = true,
        edgePadding: UIEdgeInsets = .zero
    ) {
        let shouldAnimate = animated && !reduceMotion
        cameraRequest = MapCameraRequest(region: region, animated: shouldAnimate, edgePadding: edgePadding)
        if !shouldAnimate {
            cameraPosition = .region(region)
        } else {
            withAnimation(.smooth(duration: 0.35)) {
                cameraPosition = .region(region)
            }
        }
    }

    /// Pops any pushed detail, clears a filter that would hide the place, selects its pin and centers on it.
    private func focus(onPlaceID placeID: UUID) {
        guard let place = atlas.places.first(where: { $0.id == placeID }) else { return }
        navigatedPlaceID = nil
        isDeckExpanded = false
        if let activeCategoryFilter, activeCategoryFilter != place.category {
            self.activeCategoryFilter = nil
        }
        selectedPlaceID = place.id
        moveCamera(
            to: MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude),
                span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
            )
        )
    }

    private func focusMap(on route: TravelRoute) {
        guard !route.points.isEmpty else { return }
        let lats = route.points.map(\.latitude)
        let lons = route.points.map(\.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max() else { return }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        let span = MKCoordinateSpan(
            latitudeDelta: max(0.015, (maxLat - minLat) * 1.4),
            longitudeDelta: max(0.015, (maxLon - minLon) * 1.4)
        )
        moveCamera(
            to: MKCoordinateRegion(center: center, span: span),
            edgePadding: Self.overlayEdgePadding
        )
    }
}

private struct PlaceMapPin: View {
    let place: Place
    let isSelected: Bool
    let reduceMotion: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(place.category.pinFillColor)
                .frame(width: isSelected ? 40 : 32, height: isSelected ? 40 : 32)
                .overlay(Circle().strokeBorder(.white, lineWidth: isSelected ? 3 : 2))
                .shadow(radius: isSelected ? 6 : 2)
            Image(systemName: place.category.systemImage)
                .font(isSelected ? .symbol : .symbolCompact)
                .foregroundStyle(.white)
        }
        .frame(width: 44, height: 44)
        .contentShape(.rect)
        .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: isSelected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(place.name), \(place.category.displayName)\(place.isFavorite ? ", Favorite" : "")")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Shows place preview card")
    }
}

/// Region row for the Explore deck. Same icon tile, text column and height as `CompactPlaceRow`,
/// so the two lists share one leading edge.
private struct CompactRegionRow: View {
    @EnvironmentObject private var atlas: AtlasViewModel
    @EnvironmentObject private var networkMonitor: NetworkMonitor
    let region: AtlasRegion
    let onTap: () -> Void

    var body: some View {
        AdaptiveStack(spacing: 12) {
            Button(action: onTap) {
                HStack(spacing: 12) {
                    IconTile(systemImage: iconName)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(region.name)
                            .font(.rowTitle)
                            .foregroundStyle(Color.atlasInk)
                            .lineLimit(2)
                        Text(stateLabel)
                            .font(.rowSubtitle)
                            .foregroundStyle(stateColor)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 4)
                .frame(minHeight: 48)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows this region on the map")

            if case .downloading = region.downloadState {
                Button("Cancel") {
                    atlas.cancelDownload(for: region)
                }
                .buttonStyle(.quiet)
                .accessibilityLabel("Cancel \(region.name) download")
            } else if case .available = region.downloadState {
                Button("Download") {
                    atlas.download(region: region)
                }
                .buttonStyle(.quiet)
                .disabled(networkMonitor.isOffline)
                .accessibilityLabel("Download \(region.name)")
            } else if case .failed = region.downloadState {
                Button("Retry") {
                    atlas.download(region: region)
                }
                .buttonStyle(.quiet)
                .disabled(networkMonitor.isOffline)
                .accessibilityLabel("Retry \(region.name) download")
            }
        }
    }

    private var stateColor: Color {
        if case .failed = region.downloadState { return Color.atlasClay }
        return Color.secondary
    }

    private var iconName: String {
        switch region.downloadState {
        case .available: "arrow.down.circle"
        case .downloading: "arrow.down.circle"
        case .downloaded: "checkmark.circle"
        case .failed: "exclamationmark.triangle"
        }
    }

    private var stateLabel: String {
        switch region.downloadState {
        case .available:
            return "About \(region.mapPackageSize.formatted(.byteCount(style: .file)))"
        case .downloading(let progress):
            if let detail = atlas.activeDownloadProgress[region.id] {
                return "\(Int(detail.fraction * 100))% · \(detail.completedBytes.formatted(.byteCount(style: .file)))"
            }
            return "\(Int(progress * 100))%"
        case .downloaded:
            var parts: [String] = []
            if let bytes = atlas.downloadedBytes(for: region) {
                parts.append("Offline · \(bytes.formatted(.byteCount(style: .file)))")
            } else {
                parts.append("Ready offline")
            }
            if let tiles = atlas.downloadedTiles(for: region), tiles > 0 {
                parts.append("\(tiles.formatted()) tiles")
            }
            return parts.joined(separator: " · ")
        case .failed:
            return "Download failed"
        }
    }
}

private struct CompactPlaceRow: View {
    let place: Place
    let previewPhoto: PlaceAttachment?

    var body: some View {
        AdaptiveStack(spacing: 12) {
            if let previewPhoto {
                AttachmentThumbnailView(attachment: previewPhoto, cornerRadius: 8)
                    .frame(width: 40, height: 40)
            } else {
                IconTile(systemImage: place.category.systemImage)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(place.name)
                        .font(.rowTitle)
                        .foregroundStyle(Color.atlasInk)
                    if place.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.symbolCompact)
                            .foregroundStyle(Color.atlasAmber)
                            .accessibilityLabel("Favorite")
                    }
                }
                Text(place.subtitle)
                    .font(.rowSubtitle)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(place.visitedAt, format: .dateTime.month(.abbreviated).day())
                .font(.rowDetail)
                .foregroundStyle(.secondary)
            Image(systemName: "chevron.right")
                .font(.symbolCompact)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct FinishRouteSheet: View {
    @Environment(\.dismiss) private var dismiss

    let distanceMeters: Double
    let durationSeconds: TimeInterval
    let pointCount: Int
    let onSave: (String, String) -> Void

    @State private var title: String
    @State private var note = ""

    init(
        defaultTitle: String,
        distanceMeters: Double,
        durationSeconds: TimeInterval,
        pointCount: Int,
        onSave: @escaping (String, String) -> Void
    ) {
        self.distanceMeters = distanceMeters
        self.durationSeconds = durationSeconds
        self.pointCount = pointCount
        self.onSave = onSave
        _title = State(initialValue: defaultTitle)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Distance") {
                        Text(DistanceFormatting.string(forMeters: distanceMeters)).font(.figure)
                    }
                    LabeledContent("Duration") {
                        Text(VoiceRecorderService.formattedDuration(durationSeconds)).font(.figure)
                    }
                    LabeledContent("GPS points") {
                        Text("\(pointCount)").font(.figure)
                    }
                } header: {
                    Text("Summary")
                } footer: {
                    if pointCount == 0 {
                        Text("At least one GPS point is needed to save a walk.")
                    }
                }
                Section("Details") {
                    TextField("Walk title", text: $title)
                    TextField("Note (optional)", text: $note, axis: .vertical)
                        .lineLimit(2...5)
                }
            }
            .textCase(nil)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Save walk")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Resume") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(title, note)
                        dismiss()
                    }
                    .disabled(pointCount == 0)
                }
            }
        }
    }
}

struct RegionDownloadSheet: View {
    @EnvironmentObject private var atlas: AtlasViewModel
    @EnvironmentObject private var networkMonitor: NetworkMonitor
    @Environment(\.dismiss) private var dismiss

    let currentViewport: MKCoordinateRegion?
    var onSelectRegionBounds: ((RegionBounds) -> Void)? = nil

    @State private var searchText = ""
    @State private var selectedGroup = "All"
    @State private var customName = ""

    private let catalogGroups = ["All", "Istanbul", "Turkey", "Europe", "Asia & Middle East", "Americas & Oceania"]

    private var catalogItems: [AtlasRegion] {
        let existingBySlug = Dictionary(atlas.regions.map { ($0.slug, $0) }, uniquingKeysWith: { first, _ in first })
        let merged = AtlasCatalog.regions.map { existingBySlug[$0.slug] ?? $0 }
        let groupFiltered = selectedGroup == "All"
            ? merged
            : merged.filter { $0.catalogGroup == selectedGroup }
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return groupFiltered }
        return groupFiltered.filter {
            $0.name.localizedCaseInsensitiveContains(trimmed)
                || $0.countryCode.localizedCaseInsensitiveContains(trimmed)
                || $0.catalogGroup.localizedCaseInsensitiveContains(trimmed)
        }
    }

    private var customViewportEstimateText: String? {
        guard let currentViewport else { return nil }
        let bounds = RegionBounds(
            centerLatitude: currentViewport.center.latitude,
            centerLongitude: currentViewport.center.longitude,
            latitudeDelta: currentViewport.span.latitudeDelta,
            longitudeDelta: currentViewport.span.longitudeDelta
        )
        let bytes = bounds.estimatedOfflineBytes()
        return "About \(bytes.formatted(.byteCount(style: .file))) of map tiles, up to zoom \(bounds.safeOfflineMaxZoom())"
    }

    var body: some View {
        NavigationStack {
            List {
                if networkMonitor.isOffline {
                    Section {
                        Label(
                            "Offline — connect to download new map regions",
                            systemImage: "wifi.slash"
                        )
                        .font(.rowSubtitle)
                        .foregroundStyle(Color.atlasInk)
                    }
                }

                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(catalogGroups, id: \.self) { group in
                                Button {
                                    selectedGroup = group
                                } label: {
                                    Text(group)
                                        .font(.badge)
                                        .foregroundStyle(selectedGroup == group ? Color.atlasSelectedForeground : Color.atlasInk)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(
                                            selectedGroup == group ? Color.atlasSelectedBackground : Color.atlasFieldFill,
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                }

                Section {
                    ForEach(catalogItems) { region in
                        AdaptiveStack(spacing: 12) {
                            Button {
                                if let bounds = region.bounds {
                                    onSelectRegionBounds?(bounds)
                                    dismiss()
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(region.name)
                                        .font(.rowTitle)
                                        .foregroundStyle(Color.atlasInk)
                                    Text(regionDetailSubtitle(region))
                                        .font(.rowDetail)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            Spacer()
                            regionAction(for: region)
                        }
                    }
                } header: {
                    Text("Regions (\(catalogItems.count))")
                } footer: {
                    if currentViewport == nil {
                        Text(atlas.mapConfiguration.attributionText)
                    }
                }

                if let currentViewport {
                    Section {
                        TextField("Area name, like Karaköy – Bebek", text: $customName)
                        if let customViewportEstimateText {
                            Text(customViewportEstimateText)
                                .font(.note)
                                .foregroundStyle(.secondary)
                        }
                        Button("Download this map area") {
                            let bounds = RegionBounds(
                                centerLatitude: currentViewport.center.latitude,
                                centerLongitude: currentViewport.center.longitude,
                                latitudeDelta: currentViewport.span.latitudeDelta,
                                longitudeDelta: currentViewport.span.longitudeDelta
                            )
                            atlas.addCustomRegion(name: customName, bounds: bounds)
                            customName = ""
                            dismiss()
                        }
                        .disabled(customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || networkMonitor.isOffline)
                    } header: {
                        Text("Custom area")
                    } footer: {
                        Text(atlas.mapConfiguration.attributionText)
                    }
                }
            }
            .textCase(nil)
            .scrollDismissesKeyboard(.interactively)
            .searchable(text: $searchText, prompt: "Search regions")
            .navigationTitle("Offline maps")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }

    private func regionDetailSubtitle(_ region: AtlasRegion) -> String {
        switch region.downloadState {
        case .downloading(let progress):
            if let detail = atlas.activeDownloadProgress[region.id] {
                return "\(region.catalogGroup) · \(Int(detail.fraction * 100))% · \(detail.completedTiles.formatted()) tiles · \(detail.completedBytes.formatted(.byteCount(style: .file)))"
            }
            return "\(region.catalogGroup) · \(Int(progress * 100))%"
        case .downloaded:
            var parts = [region.catalogGroup]
            if let actualBytes = atlas.downloadedBytes(for: region) {
                parts.append("\(actualBytes.formatted(.byteCount(style: .file))) on disk")
            } else {
                parts.append("~\(region.mapPackageSize.formatted(.byteCount(style: .file)))")
            }
            if let tiles = atlas.downloadedTiles(for: region), tiles > 0 {
                parts.append("\(tiles.formatted()) tiles")
            }
            return parts.joined(separator: " · ")
        case .available, .failed:
            return "\(region.catalogGroup) · ~\(region.mapPackageSize.formatted(.byteCount(style: .file)))"
        }
    }

    @ViewBuilder
    private func regionAction(for region: AtlasRegion) -> some View {
        switch region.downloadState {
        case .available:
            Button("Download") {
                atlas.download(region: region)
            }
            .buttonStyle(.quiet)
            .disabled(networkMonitor.isOffline)
            .accessibilityLabel("Download \(region.name)")
        case .downloading(let progress):
            HStack(spacing: 8) {
                ProgressView(value: progress).frame(width: 56)
                Button("Cancel") {
                    atlas.cancelDownload(for: region)
                }
                .buttonStyle(.quiet)
                .accessibilityLabel("Cancel \(region.name) download")
            }
        case .downloaded:
            Label("Ready", systemImage: "checkmark.circle")
                .font(.badge)
                .foregroundStyle(.secondary)
        case .failed:
            Button("Retry") {
                atlas.download(region: region)
            }
            .buttonStyle(.quiet)
            .disabled(networkMonitor.isOffline)
            .accessibilityLabel("Retry \(region.name) download")
        }
    }
}
#endif

import MapKit
import SwiftUI

struct AtlasHomeView: View {
    @EnvironmentObject private var atlas: AtlasViewModel
    @EnvironmentObject private var locationService: LocationService
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Binding var selectedTab: AtlasTab
    @Binding var focusedRoute: RouteFocusRequest?
    @Binding var focusedRegion: RegionFocusRequest?
    @Binding var focusedPlace: PlaceFocusRequest?

    enum AtlasMapStyleOption: String, CaseIterable, Identifiable {
        case standard = "Map"
        case hybrid = "Satellite"

        var id: String { rawValue }
    }

    @State private var mapStyleOption: AtlasMapStyleOption = .standard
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

    private var filteredPlaces: [Place] {
        atlas.recentPlaces.filter { place in
            guard let activeCategoryFilter else { return true }
            return place.category == activeCategoryFilter
        }
    }

    private var selectedPlace: Place? {
        guard let selectedPlaceID else { return nil }
        return atlas.places.first { $0.id == selectedPlaceID }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                interactiveMap
                    .ignoresSafeArea(edges: .top)

                VStack(spacing: 8) {
                    topFloatingBar
                    categoryFilterStrip
                    Spacer()

                    if locationService.isRecordingRoute {
                        routeRecordingHUD
                    } else if let selectedPlace {
                        selectedPlaceCard(selectedPlace)
                    }

                    bottomDeck
                }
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
                        )
                    )
                }
                .presentationDetents([.medium, .large])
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
            .onChange(of: focusedRoute) { _, request in
                if let routeID = request?.routeID,
                   let route = atlas.routes.first(where: { $0.id == routeID }) {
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
                        )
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
                        )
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
        if mapStyleOption == .standard {
            MapLibreAtlasMapView(
                cameraRequest: cameraRequest,
                places: filteredPlaces,
                downloadedRegions: atlas.downloadedRegions,
                routes: atlas.sortedRoutes,
                liveRoutePoints: locationService.recordedPoints,
                focusedRouteID: focusedRoute?.routeID,
                isLocationAuthorized: locationService.isAuthorized,
                selectedPlaceID: $selectedPlaceID,
                visibleRegion: $visibleRegion
            )
        } else {
            Map(position: $cameraPosition, selection: $selectedPlaceID) {
                UserAnnotation()

                ForEach(atlas.downloadedRegions) { region in
                    if let bounds = region.bounds {
                        MapCircle(
                            center: CLLocationCoordinate2D(latitude: bounds.centerLatitude, longitude: bounds.centerLongitude),
                            radius: max(6_000, bounds.latitudeDelta * 55_000)
                        )
                        .foregroundStyle(Color.atlasMoss.opacity(0.08))
                        .stroke(Color.atlasMoss.opacity(0.35), lineWidth: 1.5)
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
            .mapControls {
                MapCompass()
                MapScaleView()
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                visibleRegion = context.region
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
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .floatingChrome(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("myatlas, Offline atlas, \(atlas.downloadedRegions.count) \(atlas.downloadedRegions.count == 1 ? "region" : "regions") ready")

            Spacer()

            HStack(spacing: 8) {
                Button {
                    if mapStyleOption == .standard {
                        if let visibleRegion {
                            cameraPosition = .region(visibleRegion)
                        }
                        mapStyleOption = .hybrid
                    } else {
                        if let visibleRegion {
                            cameraRequest = MapCameraRequest(region: visibleRegion, animated: false)
                        }
                        mapStyleOption = .standard
                    }
                } label: {
                    Image(systemName: mapStyleOption == .standard ? "globe.europe.africa" : "map")
                        .font(.symbol)
                        .foregroundStyle(Color.atlasInk)
                        .frame(width: 44, height: 44)
                        .floatingChrome(in: Circle())
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityLabel(mapStyleOption == .standard ? "Switch to satellite map" : "Switch to standard map")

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
                        .floatingChrome(in: Circle())
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityLabel("Center map on my location")

                Button {
                    isShowingRegionSheet = true
                } label: {
                    Image(systemName: "arrow.down.circle")
                        .font(.symbol)
                        .foregroundStyle(Color.atlasInk)
                        .frame(width: 44, height: 44)
                        .floatingChrome(in: Circle())
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityLabel("Download map region")
            }
        }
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
            AdaptiveStack(spacing: 8) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(locationService.isRoutePaused ? Color.secondary : Color.atlasClay)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text(locationService.isRoutePaused ? "Walk paused" : "Recording walk")
                        .font(.rowTitle)
                        .foregroundStyle(Color.atlasInk)
                }
                Spacer()
                Text(VoiceRecorderService.formattedDuration(locationService.elapsedRecordingSeconds))
                    .font(.figure)
                    .foregroundStyle(Color.atlasInk)
            }

            Text("\(DistanceFormatting.string(forMeters: locationService.recordedDistanceMeters)) · \(locationService.recordedPoints.count) GPS points")
                .font(.figure)
                .foregroundStyle(.secondary)

            AdaptiveStack(spacing: 8) {
                Button {
                    if locationService.isRoutePaused {
                        locationService.resumeRouteRecording()
                    } else {
                        locationService.pauseRouteRecording()
                    }
                } label: {
                    Label(locationService.isRoutePaused ? "Resume" : "Pause", systemImage: locationService.isRoutePaused ? "play" : "pause")
                        .font(.badge)
                        .lineLimit(1)
                        .foregroundStyle(Color.atlasInk)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(Color.atlasFieldFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)

                Button {
                    placeCoordinateForSheet = locationService.currentCoordinate
                    isShowingPlaceSheet = true
                } label: {
                    Label("Pin here", systemImage: "mappin.and.ellipse")
                        .font(.badge)
                        .lineLimit(1)
                        .foregroundStyle(Color.atlasInk)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(Color.atlasFieldFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)

                Button(role: .destructive) {
                    isShowingDiscardRouteConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .font(.symbolCompact)
                        .frame(minWidth: 36, minHeight: 36)
                        .background(Color.atlasFieldFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Discard walk")

                Spacer()

                Button {
                    isShowingFinishRouteSheet = true
                } label: {
                    Text("Finish")
                        .font(.badge.weight(.semibold))
                        .lineLimit(1)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 36)
                        .background(Color.atlasPrimaryButton, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .cardSurface(cornerRadius: 20)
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

            AdaptiveStack(spacing: 4) {
                if place.attachmentCount > 0 {
                    Label("\(place.attachmentCount) attachment\(place.attachmentCount == 1 ? "" : "s")", systemImage: "paperclip")
                        .font(.note)
                        .foregroundStyle(.secondary)
                }
                Spacer()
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
                    Image(systemName: "ellipsis")
                        .font(.symbol)
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .accessibilityLabel("More actions for \(place.name)")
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
                    .frame(minHeight: 36)
                    .background(Color.atlasSelectedBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .cardSurface(cornerRadius: 20)
    }

    // MARK: - Bottom Deck

    private var bottomActionRow: some View {
        AdaptiveStack(spacing: 8) {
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
                .floatingChrome(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isDeckExpanded ? "Hide places and regions" : "Show places and regions")

            Spacer(minLength: 4)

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
                    .floatingChrome(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Record walk")
            }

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
                .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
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
            VStack(alignment: .leading, spacing: 12) {
                bottomActionRow

                Divider()

                SectionHeading(title: "Offline regions", actionTitle: "Manage") {
                    selectedTab = .offline
                }

                if atlas.regions.isEmpty {
                    let featuredIstanbul = AtlasCatalog.regions.filter {
                        $0.slug == "tr-istanbul-core" || $0.slug == "tr-istanbul-metro"
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(featuredIstanbul) { region in
                                CompactRegionPill(region: region) {
                                    if let bounds = region.bounds {
                                        moveCamera(
                                            to: MKCoordinateRegion(
                                                center: CLLocationCoordinate2D(latitude: bounds.centerLatitude, longitude: bounds.centerLongitude),
                                                span: MKCoordinateSpan(latitudeDelta: bounds.latitudeDelta, longitudeDelta: bounds.longitudeDelta)
                                            )
                                        )
                                    }
                                }
                            }
                            Button {
                                isShowingRegionSheet = true
                            } label: {
                                HStack(spacing: 6) {
                                    Text("All regions")
                                        .font(.badge)
                                    Text("\(AtlasCatalog.regions.count)")
                                        .font(.figure)
                                        .opacity(0.7)
                                }
                                .foregroundStyle(Color.atlasClay)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 52)
                                .background(Color.atlasFieldFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(atlas.regions) { region in
                                CompactRegionPill(region: region) {
                                    if let bounds = region.bounds {
                                        moveCamera(
                                            to: MKCoordinateRegion(
                                                center: CLLocationCoordinate2D(latitude: bounds.centerLatitude, longitude: bounds.centerLongitude),
                                                span: MKCoordinateSpan(latitudeDelta: bounds.latitudeDelta, longitudeDelta: bounds.longitudeDelta)
                                            )
                                        )
                                    }
                                }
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
            .padding(12)
            .cardSurface(cornerRadius: 20)
        } else {
            bottomActionRow
        }
    }

    // MARK: - Camera Helpers

    private func moveCamera(to region: MKCoordinateRegion, animated: Bool = true) {
        let shouldAnimate = animated && !reduceMotion
        cameraRequest = MapCameraRequest(region: region, animated: shouldAnimate)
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
        moveCamera(to: MKCoordinateRegion(center: center, span: span))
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

private struct CompactRegionPill: View {
    @EnvironmentObject private var atlas: AtlasViewModel
    let region: AtlasRegion
    let onTap: () -> Void

    var body: some View {
        AdaptiveStack(spacing: 8) {
            Button(action: onTap) {
                HStack(spacing: 8) {
                    Image(systemName: iconName)
                        .font(.symbol)
                        .foregroundStyle(iconColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(region.name)
                            .font(.badge)
                            .foregroundStyle(Color.atlasInk)
                        Text(stateLabel)
                            .font(.note)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(minHeight: 44)
            }
            .buttonStyle(.plain)

            if case .downloading(let progress) = region.downloadState {
                ProgressView(value: progress)
                    .frame(width: 32)
                Button {
                    atlas.cancelDownload(for: region)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Cancel \(region.name) download")
            } else if case .available = region.downloadState {
                Button {
                    atlas.download(region: region)
                } label: {
                    Text("Get")
                        .font(.badge)
                        .foregroundStyle(Color.atlasSelectedForeground)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 28)
                        .background(Color.atlasSelectedBackground, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            } else if case .failed = region.downloadState {
                Button {
                    atlas.download(region: region)
                } label: {
                    Text("Retry")
                        .font(.badge)
                        .foregroundStyle(Color.atlasClay)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 28)
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.atlasHairline))
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(Color.atlasFieldFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var iconName: String {
        switch region.downloadState {
        case .available: "arrow.down.circle"
        case .downloading: "arrow.down.circle"
        case .downloaded: "checkmark.circle"
        case .failed: "exclamationmark.triangle"
        }
    }

    private var iconColor: Color {
        switch region.downloadState {
        case .available, .downloading: Color.secondary
        case .downloaded: Color.atlasMoss
        case .failed: Color.atlasClay
        }
    }

    private var stateLabel: String {
        switch region.downloadState {
        case .available: "About \(region.mapPackageSize.formatted(.byteCount(style: .file)))"
        case .downloading(let progress): "\(Int(progress * 100))%"
        case .downloaded:
            atlas.downloadedBytes(for: region).map { "Offline · \($0.formatted(.byteCount(style: .file)))" } ?? "Ready offline"
        case .failed: "Download failed"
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
        .frame(minHeight: 48)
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
                Section("Summary") {
                    LabeledContent("Distance") {
                        Text(DistanceFormatting.string(forMeters: distanceMeters)).font(.figure)
                    }
                    LabeledContent("Duration") {
                        Text(VoiceRecorderService.formattedDuration(durationSeconds)).font(.figure)
                    }
                    LabeledContent("GPS points") {
                        Text("\(pointCount)").font(.figure)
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
                }
            }
        }
    }
}

struct RegionDownloadSheet: View {
    @EnvironmentObject private var atlas: AtlasViewModel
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

                Section("Regions (\(catalogItems.count))") {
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
                }

                Section {
                    TextField("Area name, like Karaköy – Bebek", text: $customName)
                    if let customViewportEstimateText {
                        Text(customViewportEstimateText)
                            .font(.note)
                            .foregroundStyle(.secondary)
                    }
                    Button("Download this map area") {
                        let bounds = currentViewport.map {
                            RegionBounds(
                                centerLatitude: $0.center.latitude,
                                centerLongitude: $0.center.longitude,
                                latitudeDelta: $0.span.latitudeDelta,
                                longitudeDelta: $0.span.longitudeDelta
                            )
                        }
                        atlas.addCustomRegion(name: customName, bounds: bounds)
                        customName = ""
                        dismiss()
                    }
                    .disabled(customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } header: {
                    Text("Custom area")
                } footer: {
                    Text(atlas.mapConfiguration.attributionText)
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
        if case .downloaded = region.downloadState, let actualBytes = atlas.downloadedBytes(for: region) {
            return "\(region.catalogGroup) · \(actualBytes.formatted(.byteCount(style: .file))) on disk"
        }
        return "\(region.catalogGroup) · ~\(region.mapPackageSize.formatted(.byteCount(style: .file)))"
    }

    @ViewBuilder
    private func regionAction(for region: AtlasRegion) -> some View {
        switch region.downloadState {
        case .available:
            Button("Download") {
                atlas.download(region: region)
            }
            .buttonStyle(.borderless)
            .font(.badge)
            .foregroundStyle(Color.atlasSelectedForeground)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(Color.atlasSelectedBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .frame(minHeight: 44)
        case .downloading(let progress):
            HStack(spacing: 8) {
                ProgressView(value: progress).frame(width: 56)
                Button("Cancel") {
                    atlas.cancelDownload(for: region)
                }
                .buttonStyle(.borderless)
                .font(.badge)
                .frame(minHeight: 44)
            }
        case .downloaded:
            Label("Ready", systemImage: "checkmark.circle")
                .font(.badge)
                .foregroundStyle(Color.atlasMoss)
        case .failed:
            Button("Retry") {
                atlas.download(region: region)
            }
            .buttonStyle(.bordered)
            .frame(minHeight: 44)
        }
    }
}

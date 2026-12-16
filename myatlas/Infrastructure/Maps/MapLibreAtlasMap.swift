#if os(iOS)
import CoreLocation
import MapKit
import MapLibre
#if canImport(MyAtlasCore)
import MyAtlasCore
#endif
import SwiftUI
import UIKit

struct MapCameraRequest: Equatable {
    let token: UUID
    let centerLatitude: Double
    let centerLongitude: Double
    let latitudeDelta: Double
    let longitudeDelta: Double
    let animated: Bool
    let edgePadding: UIEdgeInsets

    init(
        region: MKCoordinateRegion,
        animated: Bool = true,
        edgePadding: UIEdgeInsets = .zero
    ) {
        self.token = UUID()
        self.centerLatitude = region.center.latitude
        self.centerLongitude = region.center.longitude
        self.latitudeDelta = region.span.latitudeDelta
        self.longitudeDelta = region.span.longitudeDelta
        self.animated = animated
        self.edgePadding = edgePadding
    }

    var mkRegion: MKCoordinateRegion {
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: centerLatitude, longitude: centerLongitude),
            span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta)
        )
    }

    var coordinateBounds: MLNCoordinateBounds {
        let halfLat = max(0.002, abs(latitudeDelta) / 2.0)
        let halfLon = max(0.002, abs(longitudeDelta) / 2.0)
        return MLNCoordinateBounds(
            sw: CLLocationCoordinate2D(
                latitude: max(-85.0, centerLatitude - halfLat),
                longitude: max(-180.0, centerLongitude - halfLon)
            ),
            ne: CLLocationCoordinate2D(
                latitude: min(85.0, centerLatitude + halfLat),
                longitude: min(180.0, centerLongitude + halfLon)
            )
        )
    }
}

/// The user's position as a still dot. MapLibre's default puck pulses its halo and dot forever.
final class StillUserLocationView: MLNUserLocationAnnotationView {
    private let dot = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        dot.frame = bounds
        dot.cornerRadius = bounds.width / 2
        dot.borderWidth = 3
        dot.borderColor = UIColor.white.cgColor
        dot.shadowColor = UIColor.black.cgColor
        dot.shadowOpacity = 0.2
        dot.shadowRadius = 2
        dot.shadowOffset = CGSize(width: 0, height: 1)
        layer.addSublayer(dot)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func update() {
        dot.backgroundColor = UIColor(Color.atlasPrimaryButton).resolvedColor(with: traitCollection).cgColor
    }
}

final class AtlasPlaceAnnotation: NSObject, MLNAnnotation {
    let placeID: UUID
    @objc dynamic var coordinate: CLLocationCoordinate2D
    var title: String?
    var subtitle: String?
    var category: PlaceCategory
    var isFavorite: Bool

    init(place: Place) {
        self.placeID = place.id
        self.coordinate = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
        self.title = place.name
        self.subtitle = place.subtitle
        self.category = place.category
        self.isFavorite = place.isFavorite
        super.init()
    }

    @discardableResult
    func update(from place: Place) -> Bool {
        var didChange = false
        if coordinate.latitude != place.latitude || coordinate.longitude != place.longitude {
            coordinate = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
            didChange = true
        }
        if title != place.name {
            title = place.name
            didChange = true
        }
        if subtitle != place.subtitle {
            subtitle = place.subtitle
            didChange = true
        }
        if category != place.category {
            category = place.category
            didChange = true
        }
        if isFavorite != place.isFavorite {
            isFavorite = place.isFavorite
            didChange = true
        }
        return didChange
    }
}

private final class AtlasPlaceAnnotationView: MLNAnnotationView {
    private let selectionHaloView = UIView()
    private let badgeView = UIView()
    private let iconImageView = UIImageView()
    private let favoriteBadgeView = UIView()
    private let favoriteStarImageView = UIImageView()

    override init(annotation: MLNAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        setupView()
        apply(annotation: annotation)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }

    override var isSelected: Bool {
        didSet {
            updateSelectionAppearance(animated: true)
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        updateSelectionAppearance(animated: false)
    }

    func apply(annotation: MLNAnnotation?) {
        self.annotation = annotation
        guard let placeAnnotation = annotation as? AtlasPlaceAnnotation else { return }

        let fillColor = UIColor(placeAnnotation.category.pinFillColor)
        badgeView.backgroundColor = fillColor
        selectionHaloView.backgroundColor = fillColor.withAlphaComponent(0.22)
        selectionHaloView.layer.borderColor = fillColor.withAlphaComponent(0.55).resolvedColor(with: traitCollection).cgColor

        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        iconImageView.image = UIImage(systemName: placeAnnotation.category.systemImage, withConfiguration: symbolConfig)

        favoriteBadgeView.isHidden = !placeAnnotation.isFavorite
        accessibilityLabel = placeAnnotation.title
        updateSelectionAppearance(animated: false)
    }

    private func updateSelectionAppearance(animated: Bool) {
        let updates = {
            let scale: CGFloat = self.isSelected ? 1.18 : 1.0
            self.badgeView.transform = CGAffineTransform(scaleX: scale, y: scale)
            self.badgeView.layer.borderWidth = self.isSelected ? 2.5 : 2.0
            self.selectionHaloView.alpha = self.isSelected ? 1.0 : 0.0
            self.selectionHaloView.transform = self.isSelected
                ? .identity
                : CGAffineTransform(scaleX: 0.78, y: 0.78)
        }

        if animated {
            UIView.animate(withDuration: 0.18, delay: 0, options: [.beginFromCurrentState, .curveEaseOut], animations: updates)
        } else {
            updates()
        }
    }

    private func setupView() {
        frame = CGRect(x: 0, y: 0, width: 48, height: 48)
        backgroundColor = .clear
        scalesWithViewingDistance = false
        centerOffset = .zero

        selectionHaloView.frame = CGRect(x: 2, y: 2, width: 44, height: 44)
        selectionHaloView.layer.cornerRadius = 22
        selectionHaloView.layer.borderWidth = 2.0
        selectionHaloView.alpha = 0
        selectionHaloView.transform = CGAffineTransform(scaleX: 0.78, y: 0.78)
        selectionHaloView.isUserInteractionEnabled = false

        badgeView.frame = CGRect(x: 8, y: 8, width: 32, height: 32)
        badgeView.layer.cornerRadius = 16
        badgeView.layer.borderColor = UIColor.white.cgColor
        badgeView.layer.borderWidth = 2.0
        badgeView.layer.shadowColor = UIColor.black.cgColor
        badgeView.layer.shadowOpacity = 0.25
        badgeView.layer.shadowRadius = 4
        badgeView.layer.shadowOffset = CGSize(width: 0, height: 2)
        badgeView.isUserInteractionEnabled = false

        iconImageView.frame = CGRect(x: 6, y: 6, width: 20, height: 20)
        iconImageView.contentMode = .scaleAspectFit
        iconImageView.tintColor = .white

        favoriteBadgeView.frame = CGRect(x: 21, y: -3, width: 14, height: 14)
        favoriteBadgeView.backgroundColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.88, green: 0.60, blue: 0.10, alpha: 1.0)
                : UIColor(red: 0.78, green: 0.48, blue: 0.04, alpha: 1.0)
        }
        favoriteBadgeView.layer.cornerRadius = 7
        favoriteBadgeView.layer.borderColor = UIColor.white.cgColor
        favoriteBadgeView.layer.borderWidth = 1.5
        favoriteBadgeView.layer.shadowColor = UIColor.black.cgColor
        favoriteBadgeView.layer.shadowOpacity = 0.22
        favoriteBadgeView.layer.shadowRadius = 2
        favoriteBadgeView.layer.shadowOffset = CGSize(width: 0, height: 1)
        favoriteBadgeView.isUserInteractionEnabled = false
        favoriteBadgeView.isHidden = true

        let starConfig = UIImage.SymbolConfiguration(pointSize: 7.5, weight: .bold)
        favoriteStarImageView.frame = CGRect(x: 3, y: 3, width: 8, height: 8)
        favoriteStarImageView.image = UIImage(systemName: "star.fill", withConfiguration: starConfig)
        favoriteStarImageView.contentMode = .scaleAspectFit
        favoriteStarImageView.tintColor = .white

        favoriteBadgeView.addSubview(favoriteStarImageView)
        badgeView.addSubview(iconImageView)
        badgeView.addSubview(favoriteBadgeView)

        addSubview(selectionHaloView)
        addSubview(badgeView)
    }
}

private final class SinglePinAnnotation: NSObject, MLNAnnotation {
    @objc dynamic var coordinate: CLLocationCoordinate2D
    var title: String?
    let category: PlaceCategory

    init(coordinate: CLLocationCoordinate2D, category: PlaceCategory) {
        self.coordinate = coordinate
        self.category = category
        super.init()
    }
}

private final class SinglePinAnnotationView: MLNAnnotationView {
    private let badgeView = UIView()
    private let iconImageView = UIImageView()

    override init(annotation: MLNAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        setupView()
        apply(annotation: annotation)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }

    func apply(annotation: MLNAnnotation?) {
        self.annotation = annotation
        guard let pin = annotation as? SinglePinAnnotation else { return }
        badgeView.backgroundColor = UIColor(pin.category.pinFillColor)
        let config = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        iconImageView.image = UIImage(systemName: pin.category.systemImage, withConfiguration: config)
    }

    private func setupView() {
        frame = CGRect(x: 0, y: 0, width: 36, height: 36)
        backgroundColor = .clear
        scalesWithViewingDistance = false
        centerOffset = .zero

        badgeView.frame = CGRect(x: 2, y: 2, width: 32, height: 32)
        badgeView.layer.cornerRadius = 16
        badgeView.layer.borderColor = UIColor.white.cgColor
        badgeView.layer.borderWidth = 2.0
        badgeView.layer.shadowColor = UIColor.black.cgColor
        badgeView.layer.shadowOpacity = 0.25
        badgeView.layer.shadowRadius = 4
        badgeView.layer.shadowOffset = CGSize(width: 0, height: 2)

        iconImageView.frame = CGRect(x: 6, y: 6, width: 20, height: 20)
        iconImageView.contentMode = .scaleAspectFit
        iconImageView.tintColor = .white

        badgeView.addSubview(iconImageView)
        addSubview(badgeView)
    }
}

struct MapLibreAtlasMapView: UIViewRepresentable {
    let cameraRequest: MapCameraRequest
    let places: [Place]
    let downloadedRegions: [AtlasRegion]
    let routes: [TravelRoute]
    let liveRoutePoints: [Coordinate]
    let focusedRouteID: UUID?
    let isLocationAuthorized: Bool
    let styleURL: URL
    let resetCompassToken: UUID

    @Binding var selectedPlaceID: UUID?
    @Binding var visibleRegion: MKCoordinateRegion?
    @Binding var mapHeading: CLLocationDirection
    @Binding var mapPitch: CGFloat

    var onLongPressCoordinate: ((Coordinate) -> Void)? = nil
    var onTapEmptyMap: (() -> Void)? = nil
    var onMapLoadError: ((String?) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> MLNMapView {
        MapLibreRuntime.configureIfNeeded()
        let mapView = MLNMapView(frame: .zero, styleURL: styleURL)
        mapView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        mapView.backgroundColor = UIColor(Color.atlasCanvas)
        mapView.delegate = context.coordinator
        mapView.showsUserLocation = isLocationAuthorized
        mapView.compassView.compassVisibility = .hidden
        mapView.logoViewPosition = .bottomLeft
        mapView.logoViewMargins = CGPoint(x: 14, y: 70)
        mapView.attributionButtonPosition = .bottomRight
        mapView.attributionButtonMargins = CGPoint(x: 14, y: 70)
        mapView.attributionButton.tintColor = UIColor.secondaryLabel

        let longPress = UILongPressGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleLongPress(_:))
        )
        longPress.minimumPressDuration = 0.45
        mapView.addGestureRecognizer(longPress)

        let emptyTap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleEmptyTap(_:))
        )
        emptyTap.cancelsTouchesInView = false
        emptyTap.delegate = context.coordinator
        for recognizer in mapView.gestureRecognizers ?? [] {
            if let existingTap = recognizer as? UITapGestureRecognizer,
               existingTap.numberOfTapsRequired == 2 {
                emptyTap.require(toFail: existingTap)
            }
        }
        mapView.addGestureRecognizer(emptyTap)

        context.coordinator.mapView = mapView
        context.coordinator.emptyTapGestureRecognizer = emptyTap
        context.coordinator.currentStyleURL = styleURL
        context.coordinator.lastCameraToken = cameraRequest.token
        context.coordinator.lastResetCompassToken = resetCompassToken

        mapView.setVisibleCoordinateBounds(
            cameraRequest.coordinateBounds,
            edgePadding: cameraRequest.edgePadding,
            animated: false,
            completionHandler: nil
        )
        return mapView
    }

    func updateUIView(_ uiView: MLNMapView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.mapView = uiView

        if uiView.showsUserLocation != isLocationAuthorized {
            uiView.showsUserLocation = isLocationAuthorized
        }

        if context.coordinator.currentStyleURL != styleURL {
            context.coordinator.currentStyleURL = styleURL
            context.coordinator.isAwaitingStyleLoad = true
            context.coordinator.invalidateOverlaySignatures()
            uiView.styleURL = styleURL
        }

        if context.coordinator.lastResetCompassToken != resetCompassToken {
            context.coordinator.lastResetCompassToken = resetCompassToken
            let cam = uiView.camera
            cam.heading = 0
            cam.pitch = 0
            uiView.setCamera(cam, withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.3, animationTimingFunction: nil)
        }

        if context.coordinator.lastCameraToken != cameraRequest.token {
            context.coordinator.lastCameraToken = cameraRequest.token
            context.coordinator.isProgrammaticMove = true
            uiView.setVisibleCoordinateBounds(
                cameraRequest.coordinateBounds,
                edgePadding: cameraRequest.edgePadding,
                animated: cameraRequest.animated,
                completionHandler: nil
            )
        }

        context.coordinator.syncAnnotations(on: uiView, places: places, selectedPlaceID: selectedPlaceID)

        if !context.coordinator.isAwaitingStyleLoad, let style = uiView.style {
            context.coordinator.syncOverlays(
                in: style,
                downloadedRegions: downloadedRegions,
                routes: routes,
                liveRoutePoints: liveRoutePoints,
                focusedRouteID: focusedRouteID
            )
        }
    }

    final class Coordinator: NSObject, MLNMapViewDelegate, UIGestureRecognizerDelegate {
        private struct RegionOverlaySignature: Equatable {
            let id: UUID
            let bounds: RegionBounds?
        }

        private struct RouteOverlaySignature: Equatable {
            let id: UUID
            let points: [Coordinate]
        }

        var parent: MapLibreAtlasMapView
        weak var mapView: MLNMapView?
        weak var emptyTapGestureRecognizer: UITapGestureRecognizer?
        var currentStyleURL: URL?
        var isAwaitingStyleLoad = false
        var lastCameraToken: UUID?
        var lastResetCompassToken: UUID?
        var isProgrammaticMove = false

        private var isUpdatingSelection = false
        private var lastReportedHeading: CLLocationDirection = 0
        private var lastReportedPitch: CGFloat = 0

        private var lastRegionsSignature: [RegionOverlaySignature]?
        private var lastSavedRoutesSignature: [RouteOverlaySignature]?
        private var lastFocusedRouteSignature: RouteOverlaySignature?
        private var hasSyncedFocusedRoute = false
        private var lastLiveRoutePoints: [Coordinate]?

        private let regionsSourceID = "atlas-regions-source"
        private let regionsFillLayerID = "atlas-regions-fill"
        private let regionsStrokeLayerID = "atlas-regions-stroke"

        private let savedRoutesSourceID = "atlas-saved-routes-source"
        private let savedRoutesLayerID = "atlas-saved-routes-layer"

        private let focusedRouteSourceID = "atlas-focused-route-source"
        private let focusedRouteLayerID = "atlas-focused-route-layer"

        private let focusedRouteStartSourceID = "atlas-focused-route-start-source"
        private let focusedRouteStartLayerID = "atlas-focused-route-start-layer"

        private let focusedRouteEndSourceID = "atlas-focused-route-end-source"
        private let focusedRouteEndLayerID = "atlas-focused-route-end-layer"

        private let liveRouteSourceID = "atlas-live-route-source"
        private let liveRouteLayerID = "atlas-live-route-layer"

        init(parent: MapLibreAtlasMapView) {
            self.parent = parent
        }

        func invalidateOverlaySignatures() {
            lastRegionsSignature = nil
            lastSavedRoutesSignature = nil
            lastFocusedRouteSignature = nil
            hasSyncedFocusedRoute = false
            lastLiveRoutePoints = nil
        }

        // MARK: - Gestures

        @objc func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began,
                  let mapView,
                  let onLongPress = parent.onLongPressCoordinate else { return }
            let point = recognizer.location(in: mapView)
            let coord2D = mapView.convert(point, toCoordinateFrom: mapView)
            let coordinate = Coordinate(latitude: coord2D.latitude, longitude: coord2D.longitude)
            let feedback = UIImpactFeedbackGenerator(style: .medium)
            feedback.impactOccurred()
            Task { @MainActor in
                onLongPress(coordinate)
            }
        }

        @objc func handleEmptyTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended,
                  let mapView,
                  let onTapEmpty = parent.onTapEmptyMap else { return }
            let point = recognizer.location(in: mapView)
            if let hitView = mapView.hitTest(point, with: nil),
               isAnnotationOrControlView(hitView, stoppingAt: mapView) {
                return
            }
            Task { @MainActor in
                onTapEmpty()
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard gestureRecognizer === emptyTapGestureRecognizer, let mapView else { return true }
            if let touchedView = touch.view,
               isAnnotationOrControlView(touchedView, stoppingAt: mapView) {
                return false
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            gestureRecognizer === emptyTapGestureRecognizer
        }

        private func isAnnotationOrControlView(_ view: UIView, stoppingAt root: UIView) -> Bool {
            var cursor: UIView? = view
            while let current = cursor, current !== root {
                if current is MLNAnnotationView || current is UIControl {
                    return true
                }
                cursor = current.superview
            }
            return false
        }

        // MARK: - MLNMapViewDelegate

        func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            isAwaitingStyleLoad = false
            invalidateOverlaySignatures()
            setupOverlayLayersIfNeeded(in: style)
            syncOverlays(
                in: style,
                downloadedRegions: parent.downloadedRegions,
                routes: parent.routes,
                liveRoutePoints: parent.liveRoutePoints,
                focusedRouteID: parent.focusedRouteID
            )
        }

        func mapViewDidFinishLoadingMap(_ mapView: MLNMapView) {
            Task { @MainActor in
                self.parent.onMapLoadError?(nil)
            }
        }

        func mapViewDidFailLoadingMap(_ mapView: MLNMapView, withError error: Error) {
            let message = error.localizedDescription
            Task { @MainActor in
                self.parent.onMapLoadError?(message)
            }
        }

        func mapViewRegionIsChanging(_ mapView: MLNMapView) {
            reportCameraOrientationIfNeeded(from: mapView)
        }

        func mapView(_ mapView: MLNMapView, regionDidChangeWith reason: MLNCameraChangeReason, animated: Bool) {
            isProgrammaticMove = false
            reportCameraOrientationIfNeeded(from: mapView)

            let bounds = mapView.visibleCoordinateBounds
            let latDelta = max(0.002, abs(bounds.ne.latitude - bounds.sw.latitude))
            let lonDelta = max(0.002, abs(bounds.ne.longitude - bounds.sw.longitude))
            let center = CLLocationCoordinate2D(
                latitude: (bounds.ne.latitude + bounds.sw.latitude) / 2.0,
                longitude: (bounds.ne.longitude + bounds.sw.longitude) / 2.0
            )
            let region = MKCoordinateRegion(
                center: center,
                span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
            )
            Task { @MainActor in
                self.parent.visibleRegion = region
            }
        }

        private func reportCameraOrientationIfNeeded(from mapView: MLNMapView) {
            let heading = mapView.camera.heading
            let pitch = mapView.camera.pitch

            let shouldUpdateHeading = abs(heading - lastReportedHeading) > 0.5
                || (heading == 0 && lastReportedHeading != 0)
            let shouldUpdatePitch = abs(pitch - lastReportedPitch) > 0.5
                || (pitch == 0 && lastReportedPitch != 0)

            guard shouldUpdateHeading || shouldUpdatePitch else { return }

            if shouldUpdateHeading {
                lastReportedHeading = heading
            }
            if shouldUpdatePitch {
                lastReportedPitch = pitch
            }

            Task { @MainActor in
                if shouldUpdateHeading {
                    self.parent.mapHeading = heading
                }
                if shouldUpdatePitch {
                    self.parent.mapPitch = pitch
                }
            }
        }

        func mapView(_ mapView: MLNMapView, viewFor annotation: MLNAnnotation) -> MLNAnnotationView? {
            if annotation is MLNUserLocation {
                return StillUserLocationView(frame: CGRect(x: 0, y: 0, width: 20, height: 20))
            }
            guard let placeAnnotation = annotation as? AtlasPlaceAnnotation else { return nil }
            let reuseID = "atlas-place-pin"
            if let reused = mapView.dequeueReusableAnnotationView(withIdentifier: reuseID) as? AtlasPlaceAnnotationView {
                reused.apply(annotation: placeAnnotation)
                return reused
            }
            return AtlasPlaceAnnotationView(annotation: placeAnnotation, reuseIdentifier: reuseID)
        }

        func mapView(_ mapView: MLNMapView, didSelect annotation: MLNAnnotation) {
            guard !isUpdatingSelection,
                  let placeAnnotation = annotation as? AtlasPlaceAnnotation else { return }
            Task { @MainActor in
                self.parent.selectedPlaceID = placeAnnotation.placeID
            }
        }

        func mapView(_ mapView: MLNMapView, didDeselect annotation: MLNAnnotation) {
            guard !isUpdatingSelection,
                  let placeAnnotation = annotation as? AtlasPlaceAnnotation else { return }
            Task { @MainActor in
                if self.parent.selectedPlaceID == placeAnnotation.placeID {
                    self.parent.selectedPlaceID = nil
                }
            }
        }

        // MARK: - Diff-Based Annotations

        func syncAnnotations(on mapView: MLNMapView, places: [Place], selectedPlaceID: UUID?) {
            // Updating or removing annotations can fire selection callbacks. Guard so SwiftUI's
            // selection stays intact when editing or favoriting the selected place.
            isUpdatingSelection = true
            defer { isUpdatingSelection = false }

            let existingPlaceAnnotations = (mapView.annotations ?? []).compactMap { $0 as? AtlasPlaceAnnotation }
            var existingByID: [UUID: AtlasPlaceAnnotation] = [:]
            existingByID.reserveCapacity(existingPlaceAnnotations.count)
            for annotation in existingPlaceAnnotations {
                existingByID[annotation.placeID] = annotation
            }

            let incomingByID = Dictionary(places.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })

            let toRemove = existingPlaceAnnotations.filter { incomingByID[$0.placeID] == nil }
            if !toRemove.isEmpty {
                mapView.removeAnnotations(toRemove)
            }

            var toAdd: [AtlasPlaceAnnotation] = []
            for place in places {
                if let existing = existingByID[place.id] {
                    if existing.update(from: place),
                       let view = mapView.view(for: existing) as? AtlasPlaceAnnotationView {
                        view.apply(annotation: existing)
                    }
                } else {
                    toAdd.append(AtlasPlaceAnnotation(place: place))
                }
            }
            if !toAdd.isEmpty {
                mapView.addAnnotations(toAdd)
            }

            let currentAnnotations = (mapView.annotations ?? []).compactMap { $0 as? AtlasPlaceAnnotation }
            let desired = currentAnnotations.first { $0.placeID == selectedPlaceID }
            let currentlySelected = (mapView.selectedAnnotations.first as? AtlasPlaceAnnotation)?.placeID

            if desired?.placeID != currentlySelected {
                if let desired {
                    mapView.selectAnnotation(desired, animated: true, completionHandler: nil)
                } else {
                    for annotation in mapView.selectedAnnotations {
                        mapView.deselectAnnotation(annotation, animated: true)
                    }
                }
            }
        }

        // MARK: - Diff-Based Overlays

        private func setupOverlayLayersIfNeeded(in style: MLNStyle) {
            if style.source(withIdentifier: regionsSourceID) == nil {
                let source = MLNShapeSource(identifier: regionsSourceID, shape: nil, options: nil)
                style.addSource(source)

                let fillLayer = MLNFillStyleLayer(identifier: regionsFillLayerID, source: source)
                fillLayer.fillColor = NSExpression(forConstantValue: UIColor(Color.atlasMoss).withAlphaComponent(0.08))
                style.addLayer(fillLayer)

                let strokeLayer = MLNLineStyleLayer(identifier: regionsStrokeLayerID, source: source)
                strokeLayer.lineColor = NSExpression(forConstantValue: UIColor(Color.atlasMoss).withAlphaComponent(0.45))
                strokeLayer.lineWidth = NSExpression(forConstantValue: 1.5)
                style.addLayer(strokeLayer)
            }

            if style.source(withIdentifier: savedRoutesSourceID) == nil {
                let source = MLNShapeSource(identifier: savedRoutesSourceID, shape: nil, options: nil)
                style.addSource(source)

                let layer = MLNLineStyleLayer(identifier: savedRoutesLayerID, source: source)
                layer.lineColor = NSExpression(forConstantValue: UIColor(Color.atlasClay).withAlphaComponent(0.85))
                layer.lineWidth = NSExpression(forConstantValue: 3.5)
                layer.lineCap = NSExpression(forConstantValue: "round")
                layer.lineJoin = NSExpression(forConstantValue: "round")
                style.addLayer(layer)
            }

            if style.source(withIdentifier: focusedRouteSourceID) == nil {
                let source = MLNShapeSource(identifier: focusedRouteSourceID, shape: nil, options: nil)
                style.addSource(source)

                let layer = MLNLineStyleLayer(identifier: focusedRouteLayerID, source: source)
                layer.lineColor = NSExpression(forConstantValue: UIColor(Color.atlasAmber))
                layer.lineWidth = NSExpression(forConstantValue: 5.0)
                layer.lineCap = NSExpression(forConstantValue: "round")
                layer.lineJoin = NSExpression(forConstantValue: "round")
                style.addLayer(layer)
            }

            if style.source(withIdentifier: focusedRouteStartSourceID) == nil {
                let source = MLNShapeSource(identifier: focusedRouteStartSourceID, shape: nil, options: nil)
                style.addSource(source)

                let layer = MLNCircleStyleLayer(identifier: focusedRouteStartLayerID, source: source)
                layer.circleColor = NSExpression(forConstantValue: UIColor(Color.atlasMossButton))
                layer.circleRadius = NSExpression(forConstantValue: 7.0)
                layer.circleStrokeColor = NSExpression(forConstantValue: UIColor.white)
                layer.circleStrokeWidth = NSExpression(forConstantValue: 2.5)
                style.addLayer(layer)
            }

            if style.source(withIdentifier: focusedRouteEndSourceID) == nil {
                let source = MLNShapeSource(identifier: focusedRouteEndSourceID, shape: nil, options: nil)
                style.addSource(source)

                let layer = MLNCircleStyleLayer(identifier: focusedRouteEndLayerID, source: source)
                layer.circleColor = NSExpression(forConstantValue: UIColor(Color.atlasPrimaryButton))
                layer.circleRadius = NSExpression(forConstantValue: 7.0)
                layer.circleStrokeColor = NSExpression(forConstantValue: UIColor.white)
                layer.circleStrokeWidth = NSExpression(forConstantValue: 2.5)
                style.addLayer(layer)
            }

            if style.source(withIdentifier: liveRouteSourceID) == nil {
                let source = MLNShapeSource(identifier: liveRouteSourceID, shape: nil, options: nil)
                style.addSource(source)

                let layer = MLNLineStyleLayer(identifier: liveRouteLayerID, source: source)
                layer.lineColor = NSExpression(forConstantValue: UIColor(Color.atlasAmber))
                layer.lineWidth = NSExpression(forConstantValue: 4.5)
                layer.lineCap = NSExpression(forConstantValue: "round")
                layer.lineJoin = NSExpression(forConstantValue: "round")
                style.addLayer(layer)
            }
        }

        func syncOverlays(
            in style: MLNStyle,
            downloadedRegions: [AtlasRegion],
            routes: [TravelRoute],
            liveRoutePoints: [Coordinate],
            focusedRouteID: UUID?
        ) {
            setupOverlayLayersIfNeeded(in: style)

            let regionsSig = downloadedRegions.map { RegionOverlaySignature(id: $0.id, bounds: $0.bounds) }
            if lastRegionsSignature != regionsSig,
               let regionsSource = style.source(withIdentifier: regionsSourceID) as? MLNShapeSource {
                lastRegionsSignature = regionsSig
                let regionFeatures: [MLNShape] = downloadedRegions.compactMap { region -> MLNPolygonFeature? in
                    guard let bounds = region.bounds else { return nil }
                    let halfLat = abs(bounds.latitudeDelta) / 2.0
                    let halfLon = abs(bounds.longitudeDelta) / 2.0
                    let south = max(-85.0, bounds.centerLatitude - halfLat)
                    let north = min(85.0, bounds.centerLatitude + halfLat)
                    let west = max(-180.0, bounds.centerLongitude - halfLon)
                    let east = min(180.0, bounds.centerLongitude + halfLon)
                    var ring = [
                        CLLocationCoordinate2D(latitude: south, longitude: west),
                        CLLocationCoordinate2D(latitude: north, longitude: west),
                        CLLocationCoordinate2D(latitude: north, longitude: east),
                        CLLocationCoordinate2D(latitude: south, longitude: east),
                        CLLocationCoordinate2D(latitude: south, longitude: west)
                    ]
                    return MLNPolygonFeature(coordinates: &ring, count: UInt(ring.count))
                }
                regionsSource.shape = regionFeatures.isEmpty ? nil : MLNShapeCollectionFeature(shapes: regionFeatures)
            }

            let regularRoutes = routes.filter { $0.id != focusedRouteID }
            let savedRoutesSig = regularRoutes.map { RouteOverlaySignature(id: $0.id, points: $0.points) }
            if lastSavedRoutesSignature != savedRoutesSig,
               let savedSource = style.source(withIdentifier: savedRoutesSourceID) as? MLNShapeSource {
                lastSavedRoutesSignature = savedRoutesSig
                let features: [MLNShape] = regularRoutes.compactMap { route in
                    var coords = route.points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
                    guard coords.count > 1 else { return nil }
                    return MLNPolylineFeature(coordinates: &coords, count: UInt(coords.count))
                }
                savedSource.shape = features.isEmpty ? nil : MLNShapeCollectionFeature(shapes: features)
            }

            let focusedRoute = focusedRouteID.flatMap { targetID in
                routes.first(where: { $0.id == targetID })
            }
            let focusedSig = focusedRoute.map { RouteOverlaySignature(id: $0.id, points: $0.points) }
            if !hasSyncedFocusedRoute || lastFocusedRouteSignature != focusedSig {
                hasSyncedFocusedRoute = true
                lastFocusedRouteSignature = focusedSig

                let focusedSource = style.source(withIdentifier: focusedRouteSourceID) as? MLNShapeSource
                let startSource = style.source(withIdentifier: focusedRouteStartSourceID) as? MLNShapeSource
                let endSource = style.source(withIdentifier: focusedRouteEndSourceID) as? MLNShapeSource

                if let focusedRoute, focusedRoute.points.count >= 2 {
                    var coords = focusedRoute.points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
                    focusedSource?.shape = MLNPolylineFeature(coordinates: &coords, count: UInt(coords.count))

                    if let startCoord = coords.first {
                        let startFeature = MLNPointFeature()
                        startFeature.coordinate = startCoord
                        startSource?.shape = startFeature
                    } else {
                        startSource?.shape = nil
                    }

                    if let endCoord = coords.last {
                        let endFeature = MLNPointFeature()
                        endFeature.coordinate = endCoord
                        endSource?.shape = endFeature
                    } else {
                        endSource?.shape = nil
                    }
                } else {
                    focusedSource?.shape = nil
                    startSource?.shape = nil
                    endSource?.shape = nil
                }
            }

            if lastLiveRoutePoints != liveRoutePoints,
               let liveSource = style.source(withIdentifier: liveRouteSourceID) as? MLNShapeSource {
                lastLiveRoutePoints = liveRoutePoints
                if liveRoutePoints.count > 1 {
                    var coords = liveRoutePoints.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
                    liveSource.shape = MLNPolylineFeature(coordinates: &coords, count: UInt(coords.count))
                } else {
                    liveSource.shape = nil
                }
            }
        }
    }
}

struct MapLibreMiniMapView: UIViewRepresentable {
    let coordinate: Coordinate
    let category: PlaceCategory
    var zoomLevel: Double = 13.5
    var styleURL: URL = MapLibreRuntime.openFreeMapLibertyStyleURL
    var isInteractive: Bool = true
    var onTapCoordinate: ((Coordinate) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> MLNMapView {
        MapLibreRuntime.configureIfNeeded()
        let mapView = MLNMapView(frame: .zero, styleURL: styleURL)
        mapView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        mapView.backgroundColor = UIColor(Color.atlasCanvas)
        mapView.delegate = context.coordinator
        mapView.compassView.compassVisibility = .hidden
        mapView.isRotateEnabled = false
        mapView.isPitchEnabled = false
        mapView.isScrollEnabled = isInteractive
        mapView.isZoomEnabled = isInteractive
        mapView.attributionButtonMargins = CGPoint(x: 6, y: 6)
        mapView.logoViewMargins = CGPoint(x: 6, y: 6)
        mapView.attributionButton.tintColor = UIColor.secondaryLabel

        let center = CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
        mapView.setCenter(center, zoomLevel: zoomLevel, animated: false)

        if onTapCoordinate != nil {
            let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
            mapView.addGestureRecognizer(tap)
            context.coordinator.mapView = mapView
        }

        context.coordinator.currentStyleURL = styleURL
        context.coordinator.syncPin(on: mapView, coordinate: center, category: category)
        return mapView
    }

    func updateUIView(_ uiView: MLNMapView, context: Context) {
        context.coordinator.parent = self

        if context.coordinator.currentStyleURL != styleURL {
            context.coordinator.currentStyleURL = styleURL
            uiView.styleURL = styleURL
        }

        if uiView.isScrollEnabled != isInteractive {
            uiView.isScrollEnabled = isInteractive
        }
        if uiView.isZoomEnabled != isInteractive {
            uiView.isZoomEnabled = isInteractive
        }

        let target = CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
        if context.coordinator.lastCenteredCoordinate?.latitude != target.latitude
            || context.coordinator.lastCenteredCoordinate?.longitude != target.longitude {
            uiView.setCenter(target, zoomLevel: zoomLevel, animated: true)
        }
        context.coordinator.syncPin(on: uiView, coordinate: target, category: category)
    }

    final class Coordinator: NSObject, MLNMapViewDelegate {
        var parent: MapLibreMiniMapView
        weak var mapView: MLNMapView?
        var currentStyleURL: URL?
        var lastCenteredCoordinate: CLLocationCoordinate2D?
        private var lastCategory: PlaceCategory?

        init(parent: MapLibreMiniMapView) {
            self.parent = parent
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let mapView, let onTap = parent.onTapCoordinate else { return }
            let point = recognizer.location(in: mapView)
            let tapped = mapView.convert(point, toCoordinateFrom: mapView)
            let coord = Coordinate(latitude: tapped.latitude, longitude: tapped.longitude)
            Task { @MainActor in
                onTap(coord)
            }
        }

        func mapView(_ mapView: MLNMapView, viewFor annotation: MLNAnnotation) -> MLNAnnotationView? {
            guard let pin = annotation as? SinglePinAnnotation else { return nil }
            let reuseID = "mini-pin"
            if let reused = mapView.dequeueReusableAnnotationView(withIdentifier: reuseID) as? SinglePinAnnotationView {
                reused.apply(annotation: pin)
                return reused
            }
            return SinglePinAnnotationView(annotation: pin, reuseIdentifier: reuseID)
        }

        func syncPin(on mapView: MLNMapView, coordinate: CLLocationCoordinate2D, category: PlaceCategory) {
            guard lastCenteredCoordinate?.latitude != coordinate.latitude
                || lastCenteredCoordinate?.longitude != coordinate.longitude
                || lastCategory != category else {
                return
            }
            lastCenteredCoordinate = coordinate
            lastCategory = category
            if let existing = mapView.annotations {
                mapView.removeAnnotations(existing)
            }
            let pin = SinglePinAnnotation(coordinate: coordinate, category: category)
            mapView.addAnnotation(pin)
        }
    }
}
#endif

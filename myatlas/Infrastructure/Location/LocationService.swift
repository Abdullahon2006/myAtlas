#if os(iOS)
import CoreLocation
import Foundation
import MapKit
#if canImport(MyAtlasCore)
import MyAtlasCore
#endif

struct PlaceSearchSuggestion: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let subtitle: String
    let coordinate: Coordinate
}

private final class ContinuationSlot: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Coordinate?, Never>?
    private var activeToken: UUID?

    func replace(with newContinuation: CheckedContinuation<Coordinate?, Never>, token: UUID) {
        lock.lock()
        let previous = continuation
        continuation = newContinuation
        activeToken = token
        lock.unlock()
        previous?.resume(returning: nil)
    }

    func resume(with coordinate: Coordinate?, expectedToken: UUID? = nil) {
        lock.lock()
        if let expectedToken, activeToken != expectedToken {
            lock.unlock()
            return
        }
        let current = continuation
        continuation = nil
        activeToken = nil
        lock.unlock()
        current?.resume(returning: coordinate)
    }
}

private final class AuthContinuationSlot: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<CLAuthorizationStatus, Never>?
    private var activeToken: UUID?

    func replace(with newContinuation: CheckedContinuation<CLAuthorizationStatus, Never>, token: UUID) {
        lock.lock()
        let previous = continuation
        continuation = newContinuation
        activeToken = token
        lock.unlock()
        previous?.resume(returning: .notDetermined)
    }

    func resume(with status: CLAuthorizationStatus, expectedToken: UUID? = nil) {
        lock.lock()
        if let expectedToken, activeToken != expectedToken {
            lock.unlock()
            return
        }
        let current = continuation
        continuation = nil
        activeToken = nil
        lock.unlock()
        current?.resume(returning: status)
    }
}

private final class BackgroundSessionHolder: @unchecked Sendable {
    var session: CLBackgroundActivitySession?

    func invalidate() {
        session?.invalidate()
        session = nil
    }
}

@MainActor
final class LocationService: NSObject, ObservableObject {
    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    @Published private(set) var currentCoordinate: Coordinate?
    @Published private(set) var isRequestingLocation = false
    @Published var locationErrorMessage: String?

    // Opt-in route recording state (supports background tracking during active walks)
    @Published private(set) var isRecordingRoute = false
    @Published private(set) var isRoutePaused = false
    @Published private(set) var isBackgroundTrackingActive = false
    @Published var recoveredWalkNotice: String?
    @Published private(set) var activeRouteTitle = ""
    @Published private(set) var routeStartedAt: Date?
    @Published private(set) var recordedPoints: [Coordinate] = []
    @Published private(set) var recordedDistanceMeters: Double = 0
    @Published private(set) var elapsedRecordingSeconds: TimeInterval = 0

    private let manager: CLLocationManager
    private let geocoder = CLGeocoder()
    private let locationSlot = ContinuationSlot()
    private let authSlot = AuthContinuationSlot()
    private let backgroundSessionHolder = BackgroundSessionHolder()
    private var authTimeoutTask: Task<Void, Never>?
    private var locationTimeoutTask: Task<Void, Never>?
    private var routeTimerTask: Task<Void, Never>?
    private var activeSegmentStart: Date?
    private var accumulatedActiveSeconds: TimeInterval = 0
    private var pointsSinceLastDraftSave = 0

    override init() {
        let locationManager = CLLocationManager()
        self.manager = locationManager
        self.authorizationStatus = locationManager.authorizationStatus
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 6
        locationManager.activityType = .fitness
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.showsBackgroundLocationIndicator = true
        restoreActiveWalkDraftIfNeeded()
    }

    deinit {
        locationSlot.resume(with: nil)
        authSlot.resume(with: .notDetermined)
        authTimeoutTask?.cancel()
        locationTimeoutTask?.cancel()
        routeTimerTask?.cancel()
        backgroundSessionHolder.invalidate()
    }

    var isAuthorized: Bool {
        authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways
    }

    var isDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    private var supportsBackgroundLocationMode: Bool {
        ((Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]) ?? []).contains("location")
    }

    private var currentActiveSeconds: TimeInterval {
        if !isRoutePaused, let segmentStart = activeSegmentStart {
            return accumulatedActiveSeconds + Date().timeIntervalSince(segmentStart)
        }
        return accumulatedActiveSeconds
    }

    private static var activeWalkDraftURL: URL? {
        try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ).appendingPathComponent("active_walk_draft.json")
    }

    func requestCurrentCoordinate() async -> Coordinate? {
        locationErrorMessage = nil

        if authorizationStatus == .notDetermined {
            let authToken = UUID()
            authTimeoutTask?.cancel()

            let resolvedStatus: CLAuthorizationStatus = await withCheckedContinuation { continuation in
                authSlot.replace(with: continuation, token: authToken)
                manager.requestWhenInUseAuthorization()

                authTimeoutTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(15))
                    guard !Task.isCancelled, let self else { return }
                    self.authSlot.resume(with: self.authorizationStatus, expectedToken: authToken)
                }
            }

            authTimeoutTask?.cancel()
            authTimeoutTask = nil
            authorizationStatus = resolvedStatus
        }

        if isDenied {
            locationErrorMessage = "Location access is off. You can still tap the map or enter coordinates offline."
            return nil
        }

        guard isAuthorized else {
            return nil
        }

        isRequestingLocation = true
        let token = UUID()
        locationTimeoutTask?.cancel()

        let result: Coordinate? = await withCheckedContinuation { continuation in
            locationSlot.replace(with: continuation, token: token)
            manager.requestLocation()

            locationTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(6))
                guard !Task.isCancelled, let self else { return }
                self.locationSlot.resume(with: self.currentCoordinate, expectedToken: token)
            }
        }

        locationTimeoutTask?.cancel()
        locationTimeoutTask = nil
        isRequestingLocation = false
        return result
    }

    func reverseGeocodeSubtitle(for coordinate: Coordinate) async -> String? {
        if geocoder.isGeocoding {
            geocoder.cancelGeocode()
        }
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let placemarks = try? await geocoder.reverseGeocodeLocation(location),
              let first = placemarks.first else {
            return nil
        }
        let parts = [first.locality ?? first.subAdministrativeArea, first.country]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    func searchPlaces(query: String, near region: MKCoordinateRegion?) async -> (suggestions: [PlaceSearchSuggestion], offlineNotice: String?) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return ([], nil) }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmed
        if let region {
            request.region = region
        }

        do {
            let response = try await MKLocalSearch(request: request).start()
            let results = response.mapItems.prefix(8).compactMap { item -> PlaceSearchSuggestion? in
                guard let name = item.name else { return nil }
                let coord = item.placemark.coordinate
                let subtitleParts = [
                    item.placemark.locality ?? item.placemark.administrativeArea,
                    item.placemark.country
                ]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }

                return PlaceSearchSuggestion(
                    name: name,
                    subtitle: subtitleParts.isEmpty ? Coordinate(latitude: coord.latitude, longitude: coord.longitude).formattedString : subtitleParts.joined(separator: ", "),
                    coordinate: Coordinate(latitude: coord.latitude, longitude: coord.longitude)
                )
            }
            return (results, results.isEmpty ? "No places found for \"\(trimmed)\"." : nil)
        } catch {
            return ([], "Place search needs a network connection. Tap the map or use coordinates offline.")
        }
    }

    // MARK: - Route Recording

    func startRouteRecording(title: String? = nil) -> Bool {
        guard !isRecordingRoute else { return true }
        locationErrorMessage = nil
        recoveredWalkNotice = nil

        if authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if isDenied {
            locationErrorMessage = "Location permission is required to record a walk."
            return false
        }

        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        activeRouteTitle = trimmedTitle.isEmpty ? Self.defaultRouteTitle() : trimmedTitle
        routeStartedAt = .now
        recordedPoints = []
        if let currentCoordinate {
            recordedPoints.append(
                Coordinate(
                    latitude: currentCoordinate.latitude,
                    longitude: currentCoordinate.longitude,
                    altitude: currentCoordinate.altitude,
                    recordedAt: .now
                )
            )
        }
        recordedDistanceMeters = 0
        accumulatedActiveSeconds = 0
        elapsedRecordingSeconds = 0
        pointsSinceLastDraftSave = 0
        activeSegmentStart = .now
        isRecordingRoute = true
        isRoutePaused = false

        activateLocationUpdatesForWalk()
        startRouteTimer()
        return true
    }

    func pauseRouteRecording() {
        guard isRecordingRoute, !isRoutePaused else { return }
        if let activeSegmentStart {
            accumulatedActiveSeconds += Date().timeIntervalSince(activeSegmentStart)
        }
        elapsedRecordingSeconds = accumulatedActiveSeconds
        activeSegmentStart = nil
        isRoutePaused = true
        routeTimerTask?.cancel()
        routeTimerTask = nil
        deactivateLocationUpdatesForWalk()
        saveActiveWalkDraft()
    }

    func resumeRouteRecording() {
        guard isRecordingRoute, isRoutePaused else { return }
        recoveredWalkNotice = nil
        activeSegmentStart = .now
        isRoutePaused = false
        activateLocationUpdatesForWalk()
        startRouteTimer()
    }

    func stopRouteRecording(customTitle: String? = nil, note: String? = nil) -> TravelRoute? {
        guard isRecordingRoute else { return nil }
        routeTimerTask?.cancel()
        routeTimerTask = nil
        deactivateLocationUpdatesForWalk()

        let totalActive = accumulatedActiveSeconds + (activeSegmentStart.map { !isRoutePaused ? Date().timeIntervalSince($0) : 0 } ?? 0)
        accumulatedActiveSeconds = totalActive

        let started = routeStartedAt ?? .now
        let cleanTitle = customTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedTitle = cleanTitle.isEmpty
            ? (activeRouteTitle.isEmpty ? Self.defaultRouteTitle() : activeRouteTitle)
            : cleanTitle
        let cleanNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)

        let route = TravelRoute(
            title: resolvedTitle,
            startedAt: started,
            endedAt: .now,
            points: recordedPoints,
            totalDistanceMeters: recordedDistanceMeters,
            note: (cleanNote?.isEmpty == false) ? cleanNote : nil,
            activeDurationSeconds: totalActive
        )

        removeActiveWalkDraft()
        resetRouteState()
        return route.points.isEmpty ? nil : route
    }

    func discardRouteRecording() {
        routeTimerTask?.cancel()
        routeTimerTask = nil
        deactivateLocationUpdatesForWalk()
        removeActiveWalkDraft()
        resetRouteState()
    }

    func handleReturnToForeground() {
        guard isRecordingRoute, !isRoutePaused, let segmentStart = activeSegmentStart else { return }
        elapsedRecordingSeconds = accumulatedActiveSeconds + Date().timeIntervalSince(segmentStart)
        startRouteTimer()
    }

    func handleEnterBackground() {
        guard isRecordingRoute else { return }
        if !isRoutePaused, let segmentStart = activeSegmentStart {
            let now = Date()
            accumulatedActiveSeconds += now.timeIntervalSince(segmentStart)
            activeSegmentStart = now
            elapsedRecordingSeconds = accumulatedActiveSeconds
        } else {
            elapsedRecordingSeconds = accumulatedActiveSeconds
        }
        saveActiveWalkDraft()
    }

    private func activateLocationUpdatesForWalk() {
        guard isAuthorized else { return }
        if backgroundSessionHolder.session == nil {
            backgroundSessionHolder.session = CLBackgroundActivitySession()
        }
        if supportsBackgroundLocationMode {
            manager.allowsBackgroundLocationUpdates = true
        }
        manager.showsBackgroundLocationIndicator = true
        manager.pausesLocationUpdatesAutomatically = false
        manager.startUpdatingLocation()
        isBackgroundTrackingActive = true
    }

    private func deactivateLocationUpdatesForWalk() {
        manager.stopUpdatingLocation()
        if supportsBackgroundLocationMode {
            manager.allowsBackgroundLocationUpdates = false
        }
        backgroundSessionHolder.invalidate()
        isBackgroundTrackingActive = false
    }

    private func saveActiveWalkDraft() {
        guard isRecordingRoute, let startedAt = routeStartedAt, let url = Self.activeWalkDraftURL else {
            return
        }
        let draft = ActiveWalkDraft(
            title: activeRouteTitle.isEmpty ? Self.defaultRouteTitle() : activeRouteTitle,
            startedAt: startedAt,
            points: recordedPoints,
            distanceMeters: recordedDistanceMeters,
            accumulatedActiveSeconds: currentActiveSeconds,
            savedAt: .now
        )
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(draft)
            let parentDir = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
            #if os(iOS)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: url, options: .atomic)
            #endif
        } catch {
            // Draft persistence is best-effort so active tracking is never interrupted.
        }
    }

    private func removeActiveWalkDraft() {
        guard let url = Self.activeWalkDraftURL else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private func restoreActiveWalkDraftIfNeeded() {
        guard let url = Self.activeWalkDraftURL,
              FileManager.default.fileExists(atPath: url.path) else {
            return
        }
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let draft = try decoder.decode(ActiveWalkDraft.self, from: data)
            guard !draft.points.isEmpty else {
                removeActiveWalkDraft()
                return
            }
            isRecordingRoute = true
            isRoutePaused = true
            activeRouteTitle = draft.title
            routeStartedAt = draft.startedAt
            recordedPoints = draft.points
            recordedDistanceMeters = draft.distanceMeters
            accumulatedActiveSeconds = draft.accumulatedActiveSeconds
            elapsedRecordingSeconds = draft.accumulatedActiveSeconds
            recoveredWalkNotice = "Recovered your in-progress walk. Resume or save it from the Atlas tab."
        } catch {
            removeActiveWalkDraft()
        }
    }

    private func resetRouteState() {
        isRecordingRoute = false
        isRoutePaused = false
        isBackgroundTrackingActive = false
        recoveredWalkNotice = nil
        activeRouteTitle = ""
        routeStartedAt = nil
        recordedPoints = []
        recordedDistanceMeters = 0
        elapsedRecordingSeconds = 0
        accumulatedActiveSeconds = 0
        activeSegmentStart = nil
        pointsSinceLastDraftSave = 0
    }

    private func startRouteTimer() {
        routeTimerTask?.cancel()
        routeTimerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, self.isRecordingRoute, !self.isRoutePaused, let segmentStart = self.activeSegmentStart else {
                    break
                }
                self.elapsedRecordingSeconds = self.accumulatedActiveSeconds + Date().timeIntervalSince(segmentStart)
            }
        }
    }

    private static func defaultRouteTitle() -> String {
        let hour = Calendar.current.component(.hour, from: .now)
        switch hour {
        case 5..<12: return "Morning walk"
        case 12..<17: return "Afternoon walk"
        case 17..<21: return "Evening walk"
        default: return "Night walk"
        }
    }
}

extension LocationService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if status != .notDetermined {
                self.authSlot.resume(with: status)
            }
            if self.isAuthorized {
                self.locationErrorMessage = nil
                if self.isRecordingRoute && !self.isRoutePaused {
                    self.activateLocationUpdatesForWalk()
                }
            } else if self.isDenied && self.isRecordingRoute {
                self.discardRouteRecording()
                self.locationErrorMessage = "Location permission was denied, so route recording stopped."
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let validFixes: [(coordinate: Coordinate, accuracy: CLLocationAccuracy)] = locations.compactMap { location in
            guard location.horizontalAccuracy >= 0,
                  location.horizontalAccuracy <= 65 else {
                return nil
            }
            let validAltitude = location.verticalAccuracy >= 0 ? location.altitude : nil
            let coordinate = Coordinate(
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude,
                altitude: validAltitude,
                recordedAt: location.timestamp
            )
            return (coordinate: coordinate, accuracy: location.horizontalAccuracy)
        }
        guard !validFixes.isEmpty else { return }

        Task { @MainActor in
            let recentFixes = validFixes.filter {
                abs(($0.coordinate.recordedAt ?? .distantPast).timeIntervalSinceNow) <= 30
            }
            if let latestRecent = recentFixes.last?.coordinate {
                self.currentCoordinate = latestRecent
                self.locationSlot.resume(with: latestRecent)
            } else if self.isRecordingRoute, let latestValid = validFixes.last?.coordinate {
                self.currentCoordinate = latestValid
                self.locationSlot.resume(with: latestValid)
            }

            if self.isRecordingRoute && !self.isRoutePaused {
                let startThreshold = (self.routeStartedAt ?? .distantPast).addingTimeInterval(-5)
                for item in validFixes {
                    let point = item.coordinate
                    let accuracy = item.accuracy
                    guard (point.recordedAt ?? .now) >= startThreshold else { continue }

                    if let previous = self.recordedPoints.last {
                        if let prevDate = previous.recordedAt, let curDate = point.recordedAt, curDate < prevDate {
                            continue
                        }
                        let stepDistance = previous.distance(to: point)
                        let minStep = max(4.0, min(15.0, accuracy * 0.45))
                        guard stepDistance >= minStep else { continue }

                        if let prevDate = previous.recordedAt, let curDate = point.recordedAt {
                            let dt = curDate.timeIntervalSince(prevDate)
                            if dt > 0 && (stepDistance / dt) > 60.0 && accuracy > 20 {
                                continue
                            }
                        }

                        self.recordedDistanceMeters += stepDistance
                    }

                    self.recordedPoints.append(point)
                    self.pointsSinceLastDraftSave += 1
                    if self.pointsSinceLastDraftSave >= 5 {
                        self.pointsSinceLastDraftSave = 0
                        self.saveActiveWalkDraft()
                    }
                }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.isRequestingLocation = false
            self.locationSlot.resume(with: self.currentCoordinate)
            if (error as NSError).code != CLError.locationUnknown.rawValue {
                self.locationErrorMessage = "Unable to read your current location right now."
            }
        }
    }
}
#endif

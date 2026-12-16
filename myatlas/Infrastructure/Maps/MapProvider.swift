#if os(iOS)
import CoreLocation
import Foundation
import MapLibre
#if canImport(MyAtlasCore)
import MyAtlasCore
#endif
import SwiftUI
import UIKit

enum OfflineMapState: Equatable, Sendable {
    case unavailable
    case ready
    case downloading(progress: Double)
    case failed(String)
}

enum AtlasMapStyle: String, CaseIterable, Identifiable, Sendable {
    case auto
    case liberty
    case bright
    case positron
    case fiord
    case dark
    case satellite

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: "Auto"
        case .liberty: "Liberty"
        case .bright: "Bright"
        case .positron: "Positron"
        case .fiord: "Fiord"
        case .dark: "Dark"
        case .satellite: "Satellite"
        }
    }

    var subtitle: String {
        switch self {
        case .auto: "Matches Light & Dark Mode · Offline"
        case .liberty: "Classic detailed · Offline"
        case .bright: "Crisp high-contrast · Offline"
        case .positron: "Minimal light · Offline"
        case .fiord: "Deep Nordic blue · Offline"
        case .dark: "Night vector · Offline"
        case .satellite: "Apple aerial imagery · Online only"
        }
    }

    var systemImage: String {
        switch self {
        case .auto: "circle.lefthalf.filled"
        case .liberty: "map"
        case .bright: "sun.max"
        case .positron: "square.grid.2x2"
        case .fiord: "moon.stars"
        case .dark: "moon.fill"
        case .satellite: "globe.europe.africa"
        }
    }

    var isVectorOfflineCapable: Bool {
        self != .satellite
    }

    func resolvedStyleURL(for colorScheme: ColorScheme) -> URL {
        let key: String
        switch self {
        case .auto:
            key = colorScheme == .dark ? "dark" : "liberty"
        case .satellite:
            key = "liberty"
        case .liberty, .bright, .positron, .fiord, .dark:
            key = rawValue
        }

        if let bundled = Bundle.main.url(
            forResource: "mapstyle-\(key)",
            withExtension: "json",
            subdirectory: "MapStyles"
        ) ?? Bundle.main.url(
            forResource: "mapstyle-\(key)",
            withExtension: "json"
        ) {
            return bundled
        }

        return URL(string: "https://tiles.openfreemap.org/styles/\(key)")!
    }
}

enum MapLibreRuntime {
    static let openFreeMapLibertyStyleURL = URL(string: "https://tiles.openfreemap.org/styles/liberty")!
    static let openFreeMapPlanetTileJSONURL = URL(string: "https://tiles.openfreemap.org/planet")!
    private static let userAgent = "myatlas-ios/0.1.0 (offline-personal-atlas)"
    private static var isConfigured = false

    @MainActor
    static func configureIfNeeded() {
        guard !isConfigured else { return }
        isConfigured = true

        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 8
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 300
        var headers = config.httpAdditionalHeaders ?? [:]
        headers["User-Agent"] = userAgent
        config.httpAdditionalHeaders = headers

        MLNNetworkConfiguration.sharedManager.sessionConfiguration = config
        MLNOfflineStorage.shared.setMaximumAllowedMapboxTiles(100_000)
    }

    /// Fetches OpenFreeMap's live planet TileJSON and extracts the current build ID segment
    /// between `/planet/` and `/{z}` (e.g. `20261122_124456_pt`). Returns `nil` safely offline.
    static func fetchLivePlanetTileVersion() async -> String? {
        var request = URLRequest(url: openFreeMapPlanetTileJSONURL)
        request.timeoutInterval = 8
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let httpResponse = response as? HTTPURLResponse,
               !(200...299).contains(httpResponse.statusCode) {
                return nil
            }
            let payload = try JSONDecoder().decode(PlanetTileJSON.self, from: data)
            guard let tileTemplate = payload.tiles?.first else { return nil }
            return parsePlanetTileVersion(from: tileTemplate)
        } catch {
            return nil
        }
    }

    static func parsePlanetTileVersion(from tileTemplate: String) -> String? {
        guard let planetRange = tileTemplate.range(of: "/planet/") else { return nil }
        let remainder = tileTemplate[planetRange.upperBound...]
        let segment: Substring
        if let zoomRange = remainder.range(of: "/{z}") {
            segment = remainder[..<zoomRange.lowerBound]
        } else if let nextSlash = remainder.firstIndex(of: "/") {
            segment = remainder[..<nextSlash]
        } else {
            segment = remainder
        }
        let trimmed = segment.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private struct PlanetTileJSON: Decodable {
        let tiles: [String]?
    }
}

struct OfflineDownloadProgress: Equatable, Sendable {
    let fraction: Double
    let completedBytes: Int64
    let completedTiles: UInt64
    let expectedResources: UInt64

    init(
        fraction: Double,
        completedBytes: Int64 = 0,
        completedTiles: UInt64 = 0,
        expectedResources: UInt64 = 0
    ) {
        self.fraction = fraction
        self.completedBytes = completedBytes
        self.completedTiles = completedTiles
        self.expectedResources = expectedResources
    }
}

struct StoredOfflinePackInfo: Equatable, Sendable {
    let regionID: UUID
    let slug: String
    let isComplete: Bool
    let bytesOnDisk: Int64
    let completedTiles: UInt64
    let downloadedTileVersion: String?
    let isStateUnknown: Bool

    init(
        regionID: UUID,
        slug: String,
        isComplete: Bool,
        bytesOnDisk: Int64,
        completedTiles: UInt64,
        downloadedTileVersion: String? = nil,
        isStateUnknown: Bool = false
    ) {
        self.regionID = regionID
        self.slug = slug
        self.isComplete = isComplete
        self.bytesOnDisk = bytesOnDisk
        self.completedTiles = completedTiles
        self.downloadedTileVersion = downloadedTileVersion
        self.isStateUnknown = isStateUnknown
    }
}

struct MapProviderConfiguration: Sendable {
    let styleURL: URL?
    let attributionText: String
    let providerName: String

    var hasLicensedTileSource: Bool {
        styleURL != nil
    }

    static let localBoundary = MapProviderConfiguration(
        styleURL: nil,
        attributionText: "Local region index ready · MapKit provides live map preview. Configure a licensed MapLibre tile/style URL before shipping offline vector downloads. © OpenStreetMap contributors when using OSM-derived styles.",
        providerName: "Local Region Index · MapKit Preview"
    )

    static let openFreeMapLiberty = MapProviderConfiguration(
        styleURL: MapLibreRuntime.openFreeMapLibertyStyleURL,
        attributionText: "Offline vector maps by OpenFreeMap · © OpenMapTiles · © OpenStreetMap contributors.",
        providerName: "MapLibre Vector · OpenFreeMap Liberty"
    )
}

protocol MapProvider: Sendable {
    var configuration: MapProviderConfiguration { get }
    func downloadRegion(
        _ region: AtlasRegion,
        forceRefresh: Bool,
        onProgress: @escaping @Sendable (OfflineDownloadProgress) -> Void
    ) async throws
    func removeRegion(_ region: AtlasRegion) async throws
    func totalStoredPackBytes() async -> Int64
    func downloadedBytesBySlug() async -> [String: Int64]
    func storedPacks() async -> [StoredOfflinePackInfo]
}

extension MapProvider {
    func downloadRegion(
        _ region: AtlasRegion,
        onProgress: @escaping @Sendable (OfflineDownloadProgress) -> Void
    ) async throws {
        try await downloadRegion(region, forceRefresh: false, onProgress: onProgress)
    }

    func downloadedBytesBySlug() async -> [String: Int64] {
        let packs = await storedPacks()
        var result: [String: Int64] = [:]
        for pack in packs where pack.isComplete {
            result[pack.slug] = max(result[pack.slug] ?? 0, pack.bytesOnDisk)
        }
        return result
    }

    func storedPacks() async -> [StoredOfflinePackInfo] {
        []
    }
}

/// Real offline vector tile downloader backed by MapLibre Native (`MLNOfflineStorage`) and OpenFreeMap tiles.
final class MapLibreOfflineMapProvider: MapProvider, @unchecked Sendable {
    enum MapProviderError: LocalizedError {
        case missingRegionBounds
        case missingStyleURL
        case tileLimitReached
        case emptyPackVerificationFailed
        case downloadStalled
        case offlineStorageUnavailable(String)

        var errorDescription: String? {
            switch self {
            case .missingRegionBounds:
                return "This region does not have map coordinates to download."
            case .missingStyleURL:
                return "No vector map style URL is configured."
            case .tileLimitReached:
                return "Map tile limit reached for this region. Try zooming in to download a smaller area."
            case .emptyPackVerificationFailed:
                return "The offline map pack finished without saving any tiles. Check your connection and try downloading again."
            case .downloadStalled:
                return "Offline map download stalled before finishing. Check your connection and try again."
            case .offlineStorageUnavailable(let detail):
                return detail
            }
        }
    }

    let configuration: MapProviderConfiguration

    init(configuration: MapProviderConfiguration = .openFreeMapLiberty) {
        self.configuration = configuration
    }

    func downloadRegion(
        _ region: AtlasRegion,
        forceRefresh: Bool,
        onProgress: @escaping @Sendable (OfflineDownloadProgress) -> Void
    ) async throws {
        guard configuration.styleURL != nil else {
            throw MapProviderError.missingStyleURL
        }
        guard let bounds = region.bounds else {
            throw MapProviderError.missingRegionBounds
        }

        let tileVersion = await MapLibreRuntime.fetchLivePlanetTileVersion()
        try Task.checkCancellation()

        let session = await MainActor.run {
            PackDownloadSession(
                region: region,
                bounds: bounds,
                forceRefresh: forceRefresh,
                tileVersion: tileVersion,
                onProgress: onProgress
            )
        }

        try await withTaskCancellationHandler {
            try await session.run()
        } onCancel: {
            Task { @MainActor in
                session.cancel()
            }
        }
    }

    func removeRegion(_ region: AtlasRegion) async throws {
        let targetSlug = AtlasRegion.sanitizedSlug(region.slug, fallbackID: region.id)
        try await Self.removeMatchingPacks(regionID: region.id, slug: targetSlug)
    }

    func totalStoredPackBytes() async -> Int64 {
        await Self.computeTotalStoredPackBytes()
    }

    func storedPacks() async -> [StoredOfflinePackInfo] {
        await Self.collectStoredPacks()
    }

    // MARK: - Pack Storage Helpers

    @MainActor
    fileprivate static func awaitPacksLoaded() async -> [MLNOfflinePack] {
        MapLibreRuntime.configureIfNeeded()
        if let existing = MLNOfflineStorage.shared.packs {
            return existing
        }

        return await withCheckedContinuation { continuation in
            let gate = PackLoadGate(continuation: continuation)

            gate.observation = MLNOfflineStorage.shared.observe(\.packs, options: [.initial, .new]) { _, _ in
                Task { @MainActor in
                    if let loaded = MLNOfflineStorage.shared.packs {
                        gate.finish(with: loaded)
                    }
                }
            }

            MLNOfflineStorage.shared.reloadPacks()

            gate.timeoutTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                gate.finish(with: MLNOfflineStorage.shared.packs ?? [])
            }
        }
    }

    @MainActor
    fileprivate static func removeMatchingPacks(regionID: UUID, slug: String) async throws {
        let packs = await awaitPacksLoaded()
        let matching = packs.filter { pack in
            guard let context = PackContext.decode(from: pack.context) else { return false }
            return context.slug == slug || context.regionID == regionID
        }
        guard !matching.isEmpty else { return }
        try await removePacks(matching)
    }

    @MainActor
    fileprivate static func removePacks(_ packs: [MLNOfflinePack]) async throws {
        guard !packs.isEmpty else { return }
        for pack in packs {
            pack.suspend()
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                MLNOfflineStorage.shared.removePack(pack) { error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume()
                    }
                }
            }
        }
    }

    @MainActor
    fileprivate static func resolvePackStates(_ packs: [MLNOfflinePack], timeoutSeconds: Double = 3.0) async {
        let unknownPacks = packs.filter { $0.state == .unknown }
        guard !unknownPacks.isEmpty else { return }

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let gate = PackProgressGate(packs: unknownPacks, continuation: continuation)

            gate.observer = NotificationCenter.default.addObserver(
                forName: NSNotification.Name.MLNOfflinePackProgressChanged,
                object: nil,
                queue: .main
            ) { notification in
                MainActor.assumeIsolated {
                    guard let updated = notification.object as? MLNOfflinePack else { return }
                    gate.handleUpdate(for: updated)
                }
            }

            for pack in unknownPacks {
                pack.requestProgress()
            }

            if !gate.hasFinished {
                gate.timeoutTask = Task { @MainActor in
                    try? await Task.sleep(for: .seconds(timeoutSeconds))
                    gate.finish()
                }
            }
        }
    }

    @MainActor
    private static func computeTotalStoredPackBytes() async -> Int64 {
        let packs = await awaitPacksLoaded()
        await resolvePackStates(packs)
        let packSum = packs.reduce(Int64(0)) { partial, pack in
            partial + Int64(pack.progress.countOfBytesCompleted)
        }
        if packSum > 0 {
            return packSum
        }
        if !packs.isEmpty,
           let size = (try? MLNOfflineStorage.shared.databaseURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
            return Int64(size)
        }
        return 0
    }

    @MainActor
    private static func collectStoredPacks() async -> [StoredOfflinePackInfo] {
        let packs = await awaitPacksLoaded()
        await resolvePackStates(packs)
        var results: [StoredOfflinePackInfo] = []
        results.reserveCapacity(packs.count)
        for pack in packs {
            guard let context = PackContext.decode(from: pack.context) else { continue }
            let progress = pack.progress
            let isUnknown = pack.state == .unknown
            let isComplete = pack.state == .complete
                && progress.countOfBytesCompleted > 0
                && progress.countOfResourcesCompleted > 0
            results.append(
                StoredOfflinePackInfo(
                    regionID: context.regionID,
                    slug: context.slug,
                    isComplete: isComplete,
                    bytesOnDisk: Int64(progress.countOfBytesCompleted),
                    completedTiles: progress.countOfTilesCompleted,
                    downloadedTileVersion: context.tileVersion,
                    isStateUnknown: isUnknown
                )
            )
        }
        return results
    }
}

@MainActor
private final class PackProgressGate {
    private var pendingIDs: Set<ObjectIdentifier>
    private(set) var hasFinished = false
    var observer: NSObjectProtocol?
    var timeoutTask: Task<Void, Never>?
    private var continuation: CheckedContinuation<Void, Never>?

    init(packs: [MLNOfflinePack], continuation: CheckedContinuation<Void, Never>) {
        self.pendingIDs = Set(packs.map(ObjectIdentifier.init))
        self.continuation = continuation
    }

    func handleUpdate(for pack: MLNOfflinePack) {
        let id = ObjectIdentifier(pack)
        guard pendingIDs.contains(id), pack.state != .unknown else { return }
        pendingIDs.remove(id)
        if pendingIDs.isEmpty {
            finish()
        }
    }

    func finish() {
        guard !hasFinished else { return }
        hasFinished = true
        if let observer {
            NotificationCenter.default.removeObserver(observer)
            self.observer = nil
        }
        timeoutTask?.cancel()
        timeoutTask = nil
        let pending = continuation
        continuation = nil
        pending?.resume()
    }
}

@MainActor
private final class PackLoadGate {
    private var hasResumed = false
    var observation: NSKeyValueObservation?
    var timeoutTask: Task<Void, Never>?
    private var continuation: CheckedContinuation<[MLNOfflinePack], Never>?

    init(continuation: CheckedContinuation<[MLNOfflinePack], Never>) {
        self.continuation = continuation
    }

    func finish(with packs: [MLNOfflinePack]) {
        guard !hasResumed else { return }
        hasResumed = true
        observation?.invalidate()
        observation = nil
        timeoutTask?.cancel()
        timeoutTask = nil
        let pending = continuation
        continuation = nil
        pending?.resume(returning: packs)
    }
}

private struct PackContext: Codable {
    let regionID: UUID
    let slug: String
    let name: String
    let tileVersion: String?

    enum CodingKeys: String, CodingKey {
        case regionID
        case slug
        case name
        case tileVersion
    }

    init(regionID: UUID, slug: String, name: String, tileVersion: String?) {
        self.regionID = regionID
        self.slug = slug
        self.name = name
        self.tileVersion = tileVersion
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        regionID = try container.decode(UUID.self, forKey: .regionID)
        slug = try container.decode(String.self, forKey: .slug)
        name = try container.decode(String.self, forKey: .name)
        tileVersion = try container.decodeIfPresent(String.self, forKey: .tileVersion)
    }

    func encode() -> Data {
        (try? JSONEncoder().encode(self)) ?? Data()
    }

    static func decode(from data: Data) -> PackContext? {
        try? JSONDecoder().decode(PackContext.self, from: data)
    }
}

@MainActor
private final class PackDownloadSession {
    private static let stallTimeoutSeconds: Int = 45
    private static let maxConsecutiveErrors: Int = 15
    private static let fatalNetworkErrorCodes: Set<Int> = [
        NSURLErrorNotConnectedToInternet,
        NSURLErrorCannotFindHost,
        NSURLErrorCannotConnectToHost,
        NSURLErrorNetworkConnectionLost,
        NSURLErrorSecureConnectionFailed,
        NSURLErrorServerCertificateUntrusted
    ]

    private let region: AtlasRegion
    private let bounds: RegionBounds
    private let forceRefresh: Bool
    private let tileVersion: String?
    private let onProgress: @Sendable (OfflineDownloadProgress) -> Void

    private var continuation: CheckedContinuation<Void, Error>?
    private var observerTokens: [NSObjectProtocol] = []
    private var activePack: MLNOfflinePack?
    private var startTask: Task<Void, Never>?
    private var stallWatchdogTask: Task<Void, Never>?
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    private var lastCompletedResources: UInt64 = 0
    private var lastCompletedBytes: UInt64 = 0
    private var consecutiveErrorCount: Int = 0
    private var isFinished = false

    init(
        region: AtlasRegion,
        bounds: RegionBounds,
        forceRefresh: Bool,
        tileVersion: String?,
        onProgress: @escaping @Sendable (OfflineDownloadProgress) -> Void
    ) {
        self.region = region
        self.bounds = bounds
        self.forceRefresh = forceRefresh
        self.tileVersion = tileVersion
        self.onProgress = onProgress
    }

    func run() async throws {
        if isFinished || Task.isCancelled {
            throw CancellationError()
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            if self.isFinished || Task.isCancelled {
                continuation.resume(throwing: CancellationError())
                return
            }
            self.continuation = continuation
            self.start()
        }
    }

    func cancel() {
        guard !isFinished else { return }
        let packToRemove = activePack
        activePack?.suspend()
        finish(with: .failure(CancellationError()))
        if let packToRemove, packToRemove.state != .complete {
            MLNOfflineStorage.shared.removePack(packToRemove) { _ in }
        }
    }

    private func beginBackgroundTask() {
        guard backgroundTaskID == .invalid else { return }
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "myatlas-offline-pack") { [weak self] in
            Task { @MainActor [weak self] in
                self?.endBackgroundTask()
            }
        }
    }

    private func endBackgroundTask() {
        guard backgroundTaskID != .invalid else { return }
        let taskID = backgroundTaskID
        backgroundTaskID = .invalid
        UIApplication.shared.endBackgroundTask(taskID)
    }

    private func start() {
        guard !isFinished else { return }
        beginBackgroundTask()
        MapLibreRuntime.configureIfNeeded()

        startTask = Task { @MainActor [weak self] in
            guard let self, !self.isFinished else { return }
            let packs = await MapLibreOfflineMapProvider.awaitPacksLoaded()
            guard !self.isFinished else { return }

            let targetSlug = AtlasRegion.sanitizedSlug(self.region.slug, fallbackID: self.region.id)
            let matching = packs.filter { pack in
                guard let context = PackContext.decode(from: pack.context) else { return false }
                return context.slug == targetSlug || context.regionID == self.region.id
            }

            if self.forceRefresh {
                if !matching.isEmpty {
                    do {
                        try await MapLibreOfflineMapProvider.removePacks(matching)
                    } catch {
                        self.finish(with: .failure(error))
                        return
                    }
                }
                guard !self.isFinished else { return }
                self.createFreshPack(targetSlug: targetSlug)
                return
            }

            if let existing = matching.first {
                await MapLibreOfflineMapProvider.resolvePackStates([existing])
                guard !self.isFinished else { return }
                let progress = existing.progress
                if existing.state == .complete {
                    if progress.countOfBytesCompleted > 0 && progress.countOfResourcesCompleted > 0 {
                        self.onProgress(
                            OfflineDownloadProgress(
                                fraction: 1.0,
                                completedBytes: Int64(progress.countOfBytesCompleted),
                                completedTiles: progress.countOfTilesCompleted,
                                expectedResources: progress.countOfResourcesExpected
                            )
                        )
                        self.finish(with: .success(()))
                        return
                    } else {
                        // Existing pack marked complete with 0 bytes/resources is corrupt; remove and re-download fresh.
                        try? await MapLibreOfflineMapProvider.removePacks(matching)
                        guard !self.isFinished else { return }
                        self.createFreshPack(targetSlug: targetSlug)
                        return
                    }
                }

                self.attach(to: existing)
                existing.resume()
                existing.requestProgress()
                return
            }

            self.createFreshPack(targetSlug: targetSlug)
        }
    }

    private func createFreshPack(targetSlug: String) {
        guard !isFinished else { return }

        let halfLat = max(0.01, abs(bounds.latitudeDelta) / 2.0)
        let halfLon = max(0.01, abs(bounds.longitudeDelta) / 2.0)
        let sw = CLLocationCoordinate2D(
            latitude: max(-85.0, bounds.centerLatitude - halfLat),
            longitude: max(-180.0, bounds.centerLongitude - halfLon)
        )
        let ne = CLLocationCoordinate2D(
            latitude: min(85.0, bounds.centerLatitude + halfLat),
            longitude: min(180.0, bounds.centerLongitude + halfLon)
        )
        let mlBounds = MLNCoordinateBounds(sw: sw, ne: ne)
        let maxZoom = bounds.safeOfflineMaxZoom(maxTileBudget: 2_200, minZoom: 0, preferredMaxZoom: 14)

        // Always use the canonical OpenFreeMap Liberty URL so offline packs survive reinstalls
        // and share OpenMapTiles/ne2_shaded/sprite/glyph resources across all bundled styles.
        let offlineRegion = MLNTilePyramidOfflineRegion(
            styleURL: MapLibreRuntime.openFreeMapLibertyStyleURL,
            bounds: mlBounds,
            fromZoomLevel: 0,
            toZoomLevel: Double(maxZoom)
        )
        offlineRegion.includesIdeographicGlyphs = region.requiresIdeographicGlyphs

        let contextData = PackContext(
            regionID: region.id,
            slug: targetSlug,
            name: region.name,
            tileVersion: tileVersion
        ).encode()

        onProgress(OfflineDownloadProgress(fraction: 0.02))

        MLNOfflineStorage.shared.addPack(for: offlineRegion, withContext: contextData) { [weak self] pack, error in
            Task { @MainActor [weak self] in
                guard let self, !self.isFinished else { return }
                if let error {
                    self.finish(with: .failure(error))
                    return
                }
                guard let pack else {
                    self.finish(with: .failure(MapLibreOfflineMapProvider.MapProviderError.offlineStorageUnavailable(
                        "Could not initialize offline map pack."
                    )))
                    return
                }
                self.attach(to: pack)
                pack.resume()
            }
        }
    }

    private func attach(to pack: MLNOfflinePack) {
        activePack = pack
        lastCompletedResources = pack.progress.countOfResourcesCompleted
        lastCompletedBytes = pack.progress.countOfBytesCompleted
        consecutiveErrorCount = 0
        resetStallWatchdog()

        let center = NotificationCenter.default

        let progressToken = center.addObserver(
            forName: NSNotification.Name.MLNOfflinePackProgressChanged,
            object: pack,
            queue: .main
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let self, !self.isFinished,
                      let updatedPack = notification.object as? MLNOfflinePack else { return }
                self.handleProgress(updatedPack)
            }
        }

        let errorToken = center.addObserver(
            forName: NSNotification.Name.MLNOfflinePackError,
            object: pack,
            queue: .main
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let self, !self.isFinished else { return }
                let err = notification.userInfo?[MLNOfflinePackUserInfoKey.error] as? NSError
                self.handlePackError(err)
            }
        }

        let limitToken = center.addObserver(
            forName: NSNotification.Name.MLNOfflinePackMaximumMapboxTilesReached,
            object: pack,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isFinished else { return }
                let partial = self.activePack
                partial?.suspend()
                self.finish(with: .failure(MapLibreOfflineMapProvider.MapProviderError.tileLimitReached))
                if let partial {
                    MLNOfflineStorage.shared.removePack(partial) { _ in }
                }
            }
        }

        observerTokens = [progressToken, errorToken, limitToken]
    }

    private func resetStallWatchdog() {
        stallWatchdogTask?.cancel()
        stallWatchdogTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(Self.stallTimeoutSeconds))
            } catch {
                return
            }
            guard let self, !self.isFinished else { return }
            self.activePack?.suspend()
            self.finish(with: .failure(MapLibreOfflineMapProvider.MapProviderError.downloadStalled))
        }
    }

    private func handleProgress(_ pack: MLNOfflinePack) {
        let progress = pack.progress

        if progress.countOfResourcesCompleted > lastCompletedResources
            || progress.countOfBytesCompleted > lastCompletedBytes {
            lastCompletedResources = progress.countOfResourcesCompleted
            lastCompletedBytes = progress.countOfBytesCompleted
            consecutiveErrorCount = 0
            resetStallWatchdog()
        }

        if pack.state == .complete {
            if progress.countOfBytesCompleted > 0 && progress.countOfResourcesCompleted > 0 {
                onProgress(
                    OfflineDownloadProgress(
                        fraction: 1.0,
                        completedBytes: Int64(progress.countOfBytesCompleted),
                        completedTiles: progress.countOfTilesCompleted,
                        expectedResources: progress.countOfResourcesExpected
                    )
                )
                finish(with: .success(()))
            } else {
                let emptyPack = activePack
                emptyPack?.suspend()
                finish(with: .failure(MapLibreOfflineMapProvider.MapProviderError.emptyPackVerificationFailed))
                if let emptyPack {
                    MLNOfflineStorage.shared.removePack(emptyPack) { _ in }
                }
            }
            return
        }

        let fraction: Double
        if progress.countOfResourcesExpected > 0 {
            let ratio = Double(progress.countOfResourcesCompleted) / Double(progress.countOfResourcesExpected)
            fraction = max(0.02, min(0.99, ratio))
        } else {
            fraction = 0.03
        }

        onProgress(
            OfflineDownloadProgress(
                fraction: fraction,
                completedBytes: Int64(progress.countOfBytesCompleted),
                completedTiles: progress.countOfTilesCompleted,
                expectedResources: progress.countOfResourcesExpected
            )
        )
    }

    private func handlePackError(_ error: NSError?) {
        if let error,
           error.domain == NSURLErrorDomain,
           Self.fatalNetworkErrorCodes.contains(error.code) {
            activePack?.suspend()
            let message: String
            switch error.code {
            case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
                message = "Connect to the internet to download this offline map pack."
            default:
                message = error.localizedDescription
            }
            finish(with: .failure(MapLibreOfflineMapProvider.MapProviderError.offlineStorageUnavailable(message)))
            return
        }

        consecutiveErrorCount += 1
        if consecutiveErrorCount >= Self.maxConsecutiveErrors {
            activePack?.suspend()
            let detail = error?.localizedDescription ?? "Offline map download failed repeatedly."
            finish(with: .failure(MapLibreOfflineMapProvider.MapProviderError.offlineStorageUnavailable(detail)))
        }
    }

    private func finish(with result: Result<Void, Error>) {
        guard !isFinished else { return }
        isFinished = true
        startTask?.cancel()
        startTask = nil
        stallWatchdogTask?.cancel()
        stallWatchdogTask = nil
        for token in observerTokens {
            NotificationCenter.default.removeObserver(token)
        }
        observerTokens.removeAll()
        endBackgroundTask()
        let pending = continuation
        continuation = nil
        switch result {
        case .success:
            pending?.resume()
        case .failure(let error):
            pending?.resume(throwing: error)
        }
    }
}

/// Manages lightweight JSON pack manifests inside Application Support/MapPacks for unit tests or offline-stub environments.
actor LocalOfflineMapProvider: MapProvider {
    enum MapProviderError: LocalizedError {
        case invalidRegionSlug

        var errorDescription: String? {
            "The region identifier is invalid."
        }
    }

    nonisolated let configuration: MapProviderConfiguration
    private let packsDirectory: URL

    init(
        configuration: MapProviderConfiguration = .localBoundary,
        fileManager: FileManager = .default
    ) {
        self.configuration = configuration
        let appSupport = (try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? fileManager.temporaryDirectory
        let dir = appSupport.appendingPathComponent("MapPacks", isDirectory: true)
        self.packsDirectory = dir
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)

        var exclusion = URLResourceValues()
        exclusion.isExcludedFromBackup = true
        var mutableDir = dir
        try? mutableDir.setResourceValues(exclusion)
    }

    func downloadRegion(
        _ region: AtlasRegion,
        forceRefresh: Bool,
        onProgress: @escaping @Sendable (OfflineDownloadProgress) -> Void
    ) async throws {
        let targetURL = try manifestURL(for: region)
        if forceRefresh, FileManager.default.fileExists(atPath: targetURL.path) {
            try? FileManager.default.removeItem(at: targetURL)
        }

        for step in 1...10 {
            try Task.checkCancellation()
            try await Task.sleep(for: .milliseconds(90))
            try Task.checkCancellation()
            let fraction = Double(step) / 10.0
            let completedBytes = Int64(Double(max(0, region.mapPackageSize)) * fraction)
            onProgress(
                OfflineDownloadProgress(
                    fraction: fraction,
                    completedBytes: completedBytes,
                    completedTiles: UInt64(step),
                    expectedResources: 10
                )
            )
        }

        let manifest = PackManifest(
            regionID: region.id,
            slug: region.slug,
            name: region.name,
            countryCode: region.countryCode,
            bounds: region.bounds,
            estimatedTileBytes: region.mapPackageSize,
            preparedAt: .now,
            styleURL: configuration.styleURL?.absoluteString
        )
        let data = try JSONEncoder().encode(manifest)
        #if os(iOS)
        try data.write(to: targetURL, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: targetURL, options: .atomic)
        #endif
    }

    func removeRegion(_ region: AtlasRegion) async throws {
        let url = try manifestURL(for: region)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    func totalStoredPackBytes() async -> Int64 {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: packsDirectory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for url in urls {
            if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    func storedPacks() async -> [StoredOfflinePackInfo] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: packsDirectory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var packs: [StoredOfflinePackInfo] = []
        let decoder = JSONDecoder()
        for url in urls where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url),
                  let manifest = try? decoder.decode(PackManifest.self, from: data) else {
                continue
            }
            let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
            let bytes = max(Int64(fileSize ?? 0), manifest.estimatedTileBytes)
            packs.append(
                StoredOfflinePackInfo(
                    regionID: manifest.regionID,
                    slug: AtlasRegion.sanitizedSlug(manifest.slug, fallbackID: manifest.regionID),
                    isComplete: true,
                    bytesOnDisk: bytes,
                    completedTiles: 0,
                    downloadedTileVersion: nil
                )
            )
        }
        return packs
    }

    private func manifestURL(for region: AtlasRegion) throws -> URL {
        let safeSlug = AtlasRegion.sanitizedSlug(region.slug, fallbackID: region.id)
        let candidate = packsDirectory.appendingPathComponent("\(safeSlug).json", isDirectory: false).standardizedFileURL
        guard candidate.deletingLastPathComponent() == packsDirectory.standardizedFileURL else {
            throw MapProviderError.invalidRegionSlug
        }
        return candidate
    }

    private struct PackManifest: Codable {
        let regionID: UUID
        let slug: String
        let name: String
        let countryCode: String
        let bounds: RegionBounds?
        let estimatedTileBytes: Int64
        let preparedAt: Date
        let styleURL: String?
    }
}
#endif

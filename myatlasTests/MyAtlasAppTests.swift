import SwiftUI
import UIKit
import XCTest
@testable import myatlas

@MainActor
final class MyAtlasAppTests: XCTestCase {
    func testSaveNewPlaceWithPhotoGeneratesThumbnailAndCleansUpDiskOnDelete() async throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let store = AtlasStore(persistenceURL: tempRoot.appendingPathComponent("atlas.json"))
        let mediaRoot = tempRoot.appendingPathComponent("Media", isDirectory: true)
        let mediaStore = try MediaStore(baseDirectory: mediaRoot)
        let viewModel = AtlasViewModel(store: store, mediaStore: mediaStore)

        let imageData = makeTestJPEGData()
        let saved = await viewModel.saveNewPlace(
            name: "  Belem Tower  ",
            subtitle: "  Lisbon, PT  ",
            latitude: 38.6916,
            longitude: -9.2160,
            visitedAt: .now,
            category: .culture,
            isFavorite: true,
            rating: 5,
            note: "  River breeze  ",
            photoItemsData: [imageData],
            pendingVoiceURL: nil,
            pendingVoiceDuration: 0
        )

        XCTAssertEqual(saved.name, "Belem Tower")
        XCTAssertEqual(saved.subtitle, "Lisbon, PT")
        XCTAssertEqual(saved.note, "River breeze")
        XCTAssertEqual(saved.attachmentCount, 1)

        let attachments = viewModel.attachments(for: saved.id)
        XCTAssertEqual(attachments.count, 1)
        let thumbImage = await viewModel.loadThumbnailImage(for: attachments[0])
        XCTAssertNotNil(thumbImage)

        let photoURL = mediaStore.fileURL(for: attachments[0])
        XCTAssertNotNil(photoURL)
        if let photoURL {
            XCTAssertTrue(FileManager.default.fileExists(atPath: photoURL.path))
        }

        viewModel.delete(place: saved)
        try await Task.sleep(for: .milliseconds(250))

        XCTAssertTrue(viewModel.places.isEmpty)
        XCTAssertTrue(viewModel.attachments.isEmpty)
        if let photoURL {
            XCTAssertFalse(FileManager.default.fileExists(atPath: photoURL.path))
        }
    }

    func testCompleteBackupArchiveRoundTripRestoresPlacesAndMedia() async throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let sourceStore = AtlasStore(persistenceURL: tempRoot.appendingPathComponent("source.json"))
        let sourceMedia = try MediaStore(baseDirectory: tempRoot.appendingPathComponent("SourceMedia", isDirectory: true))
        let sourceVM = AtlasViewModel(store: sourceStore, mediaStore: sourceMedia)

        let saved = await sourceVM.saveNewPlace(
            name: "Alfama",
            subtitle: "Lisbon",
            latitude: 38.7117,
            longitude: -9.1303,
            visitedAt: .now,
            category: .gem,
            isFavorite: true,
            rating: 5,
            note: "Tiled alleys",
            photoItemsData: [makeTestJPEGData()],
            pendingVoiceURL: nil,
            pendingVoiceDuration: 0
        )

        let backupData = try await sourceVM.buildCompleteBackupData()

        let targetStore = AtlasStore(persistenceURL: tempRoot.appendingPathComponent("target.json"))
        let targetMedia = try MediaStore(baseDirectory: tempRoot.appendingPathComponent("TargetMedia", isDirectory: true))
        let targetVM = AtlasViewModel(store: targetStore, mediaStore: targetMedia)

        let restoredCount = try await targetVM.importBackup(from: backupData, merge: false)
        XCTAssertEqual(restoredCount, 1)
        XCTAssertEqual(targetVM.places.first?.id, saved.id)
        XCTAssertEqual(targetVM.attachments.count, 1)
        let restoredThumb = await targetVM.loadThumbnailImage(for: targetVM.attachments[0])
        XCTAssertNotNil(restoredThumb)
    }

    func testMediaStoreRejectsInvalidFilenamesAndInvalidImages() async throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let mediaStore = try MediaStore(baseDirectory: tempRoot)

        for badName in ["", ".", "..", "Thumbnails", "a/b.jpg", "../escape.jpg"] {
            do {
                _ = try await mediaStore.save(Data([1, 2, 3]), filename: badName)
                if badName != "Thumbnails" {
                    XCTFail("Expected invalidFilename for \(badName)")
                }
            } catch {
                // Expected for invalid paths.
            }
        }

        do {
            _ = try await mediaStore.saveProcessedPhoto(Data("not an image".utf8))
            XCTFail("Expected encoding error for non-image bytes")
        } catch {
            // Expected.
        }
    }

    func testDownloadAndCancelRegionViaProvider() async throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let provider = MockSlowMapProvider()
        let store = AtlasStore(persistenceURL: tempRoot.appendingPathComponent("atlas.json"))
        let mediaStore = try MediaStore(baseDirectory: tempRoot.appendingPathComponent("Media", isDirectory: true))
        let viewModel = AtlasViewModel(store: store, mediaStore: mediaStore, mapProvider: provider)

        let tokyo = AtlasCatalog.regions[1]
        viewModel.download(region: tokyo)
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertTrue(viewModel.regions.first?.downloadState.isDownloading == true)

        viewModel.cancelDownload(for: tokyo)
        XCTAssertEqual(viewModel.regions.first?.downloadState, .available)

        // Immediate retry after cancel must not be clobbered by old task cancellation.
        viewModel.download(region: tokyo)
        try await Task.sleep(for: .milliseconds(450))
        XCTAssertEqual(viewModel.regions.first?.downloadState, .downloaded)
    }

    func testReconcileOfflinePacksDowngradesMissingPacksAndSyncsValidDiskMetrics() async throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        var missingPackRegion = AtlasCatalog.regions[0]
        missingPackRegion.downloadState = .downloaded
        missingPackRegion.downloadedAt = .now
        missingPackRegion.tileCount = 300

        var validPackRegion = AtlasCatalog.regions[1]
        validPackRegion.downloadState = .downloaded
        validPackRegion.downloadedAt = .now

        var unknownStateRegion = AtlasCatalog.regions[2]
        unknownStateRegion.downloadState = .downloaded
        unknownStateRegion.downloadedAt = .now
        unknownStateRegion.tileCount = 120

        let storedPacks = [
            StoredOfflinePackInfo(
                regionID: validPackRegion.id,
                slug: validPackRegion.slug,
                isComplete: true,
                bytesOnDisk: 18_500_000,
                completedTiles: 420,
                downloadedTileVersion: nil
            ),
            StoredOfflinePackInfo(
                regionID: unknownStateRegion.id,
                slug: unknownStateRegion.slug,
                isComplete: false,
                bytesOnDisk: 0,
                completedTiles: 0,
                downloadedTileVersion: nil,
                isStateUnknown: true
            )
        ]

        let provider = MockSlowMapProvider(
            configuration: .openFreeMapLiberty,
            packs: storedPacks
        )
        let store = AtlasStore(
            regions: [missingPackRegion, validPackRegion, unknownStateRegion],
            persistenceURL: tempRoot.appendingPathComponent("atlas.json")
        )
        let mediaStore = try MediaStore(baseDirectory: tempRoot.appendingPathComponent("Media", isDirectory: true))
        let viewModel = AtlasViewModel(store: store, mediaStore: mediaStore, mapProvider: provider)

        await viewModel.reconcileOfflinePacks()

        let reconciledMissing = viewModel.regions.first { $0.id == missingPackRegion.id }
        XCTAssertEqual(reconciledMissing?.downloadState, .available)
        XCTAssertNil(reconciledMissing?.downloadedAt)
        XCTAssertNil(reconciledMissing?.tileCount)
        XCTAssertNil(reconciledMissing?.downloadedTileVersion)

        let reconciledValid = try XCTUnwrap(viewModel.regions.first { $0.id == validPackRegion.id })
        XCTAssertEqual(reconciledValid.downloadState, .downloaded)
        XCTAssertEqual(reconciledValid.tileCount, 420)
        XCTAssertEqual(viewModel.downloadedBytes(for: reconciledValid), 18_500_000)
        XCTAssertEqual(viewModel.downloadedTiles(for: reconciledValid), 420)
        XCTAssertEqual(viewModel.actualMapPackBytes, 18_500_000)

        let reconciledUnknown = try XCTUnwrap(viewModel.regions.first { $0.id == unknownStateRegion.id })
        XCTAssertEqual(reconciledUnknown.downloadState, .downloaded)
        XCTAssertEqual(reconciledUnknown.tileCount, 120)
    }

    func testDerivedCachesUpdateAcrossPlaceEntryAndRouteMutations() async throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let provider = MockSlowMapProvider()
        let store = AtlasStore(persistenceURL: tempRoot.appendingPathComponent("atlas.json"))
        let mediaStore = try MediaStore(baseDirectory: tempRoot.appendingPathComponent("Media", isDirectory: true))
        let viewModel = AtlasViewModel(store: store, mediaStore: mediaStore, mapProvider: provider)

        let olderPlace = Place(
            name: "Galata",
            subtitle: "Istanbul",
            latitude: 41.0256,
            longitude: 28.9741,
            visitedAt: Date(timeIntervalSince1970: 1_000),
            category: .viewpoint,
            isFavorite: false
        )
        let newerPlace = Place(
            name: "Moda",
            subtitle: "Istanbul",
            latitude: 40.9800,
            longitude: 29.0250,
            visitedAt: Date(timeIntervalSince1970: 2_000),
            category: .nature,
            isFavorite: true
        )

        viewModel.add(place: olderPlace)
        viewModel.add(place: newerPlace)
        XCTAssertEqual(viewModel.recentPlaces.map(\.id), [newerPlace.id, olderPlace.id])
        XCTAssertEqual(viewModel.summaryStats.totalPlaces, 2)
        XCTAssertEqual(viewModel.summaryStats.favoritePlaces, 1)

        var updatedOlder = olderPlace
        updatedOlder.isFavorite = true
        updatedOlder.visitedAt = Date(timeIntervalSince1970: 3_000)
        viewModel.update(place: updatedOlder)
        XCTAssertEqual(viewModel.recentPlaces.map(\.id), [olderPlace.id, newerPlace.id])
        XCTAssertEqual(viewModel.summaryStats.favoritePlaces, 2)

        let entry = JournalEntry(placeID: olderPlace.id, title: "Sunset", body: "Golden light over the Horn")
        viewModel.add(entry: entry)
        XCTAssertEqual(viewModel.entries(for: olderPlace.id).map(\.id), [entry.id])
        XCTAssertEqual(viewModel.summaryStats.journalEntryCount, 1)

        await viewModel.addPhotoAndAwait(makeTestJPEGData(), to: olderPlace.id)
        XCTAssertEqual(viewModel.attachments(for: olderPlace.id).count, 1)
        XCTAssertEqual(viewModel.summaryStats.photoCount, 1)

        let earlierRoute = TravelRoute(
            title: "Morning loop",
            startedAt: Date(timeIntervalSince1970: 1_000),
            endedAt: Date(timeIntervalSince1970: 1_600),
            points: [Coordinate(latitude: 41.02, longitude: 28.97), Coordinate(latitude: 41.03, longitude: 28.98)],
            totalDistanceMeters: 1_200
        )
        let laterRoute = TravelRoute(
            title: "Evening stroll",
            startedAt: Date(timeIntervalSince1970: 5_000),
            endedAt: Date(timeIntervalSince1970: 5_900),
            points: [Coordinate(latitude: 41.01, longitude: 28.96), Coordinate(latitude: 41.02, longitude: 28.97)],
            totalDistanceMeters: 800
        )
        viewModel.add(route: earlierRoute)
        viewModel.add(route: laterRoute)
        XCTAssertEqual(viewModel.sortedRoutes.map(\.id), [laterRoute.id, earlierRoute.id])
        XCTAssertEqual(viewModel.summaryStats.routeCount, 2)
        XCTAssertEqual(viewModel.summaryStats.totalRouteDistanceMeters, 2_000, accuracy: 0.01)

        viewModel.delete(route: laterRoute)
        XCTAssertEqual(viewModel.sortedRoutes.map(\.id), [earlierRoute.id])
        XCTAssertEqual(viewModel.summaryStats.routeCount, 1)
        XCTAssertEqual(viewModel.summaryStats.totalRouteDistanceMeters, 1_200, accuracy: 0.01)

        viewModel.delete(place: updatedOlder)
        XCTAssertEqual(viewModel.recentPlaces.map(\.id), [newerPlace.id])
        XCTAssertTrue(viewModel.entries(for: olderPlace.id).isEmpty)
        XCTAssertTrue(viewModel.attachments(for: olderPlace.id).isEmpty)
        XCTAssertEqual(viewModel.summaryStats.totalPlaces, 1)
        XCTAssertEqual(viewModel.summaryStats.journalEntryCount, 0)
        XCTAssertEqual(viewModel.summaryStats.photoCount, 0)
    }

    func testAtlasMapStyleResolvedURLsAndOfflineCapability() {
        XCTAssertTrue(AtlasMapStyle.auto.isVectorOfflineCapable)
        XCTAssertTrue(AtlasMapStyle.liberty.isVectorOfflineCapable)
        XCTAssertTrue(AtlasMapStyle.bright.isVectorOfflineCapable)
        XCTAssertTrue(AtlasMapStyle.positron.isVectorOfflineCapable)
        XCTAssertTrue(AtlasMapStyle.fiord.isVectorOfflineCapable)
        XCTAssertTrue(AtlasMapStyle.dark.isVectorOfflineCapable)
        XCTAssertFalse(AtlasMapStyle.satellite.isVectorOfflineCapable)

        let autoLight = AtlasMapStyle.auto.resolvedStyleURL(for: .light)
        let autoDark = AtlasMapStyle.auto.resolvedStyleURL(for: .dark)
        XCTAssertTrue(autoLight.absoluteString.contains("liberty"))
        XCTAssertTrue(autoDark.absoluteString.contains("dark"))
        XCTAssertNotEqual(autoLight, autoDark)

        XCTAssertTrue(AtlasMapStyle.liberty.resolvedStyleURL(for: .dark).absoluteString.contains("liberty"))
        XCTAssertTrue(AtlasMapStyle.dark.resolvedStyleURL(for: .light).absoluteString.contains("dark"))
        XCTAssertTrue(AtlasMapStyle.fiord.resolvedStyleURL(for: .light).absoluteString.contains("fiord"))
        XCTAssertTrue(AtlasMapStyle.bright.resolvedStyleURL(for: .dark).absoluteString.contains("bright"))
        XCTAssertTrue(AtlasMapStyle.positron.resolvedStyleURL(for: .dark).absoluteString.contains("positron"))
    }

    func testDistanceFormattingPaceAndElevation() {
        XCTAssertEqual(DistanceFormatting.paceString(secondsPerKm: 300), "5:00 /km")
        XCTAssertEqual(DistanceFormatting.paceString(secondsPerKm: 335), "5:35 /km")
        XCTAssertEqual(DistanceFormatting.paceString(secondsPerKm: 0), "--:-- /km")
        XCTAssertEqual(DistanceFormatting.paceString(secondsPerKm: -10), "--:-- /km")
        XCTAssertEqual(DistanceFormatting.paceString(secondsPerKm: .nan), "--:-- /km")
        XCTAssertEqual(DistanceFormatting.paceString(secondsPerKm: .infinity), "--:-- /km")
        XCTAssertEqual(DistanceFormatting.paceString(secondsPerKm: 9_999), "99:59 /km")

        XCTAssertEqual(DistanceFormatting.elevationString(meters: 142.6), "+143 m")
        XCTAssertEqual(DistanceFormatting.elevationString(meters: 0), "+0 m")
        XCTAssertEqual(DistanceFormatting.elevationString(meters: -5), "+0 m")
        XCTAssertEqual(DistanceFormatting.elevationString(meters: .nan), "+0 m")
    }

    private func makeTestJPEGData() -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64))
        let image = renderer.image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        return image.jpegData(compressionQuality: 0.9) ?? Data()
    }
}

private struct MockSlowMapProvider: MapProvider {
    let configuration: MapProviderConfiguration
    let packs: [StoredOfflinePackInfo]

    init(
        configuration: MapProviderConfiguration = .localBoundary,
        packs: [StoredOfflinePackInfo] = []
    ) {
        self.configuration = configuration
        self.packs = packs
    }

    func downloadRegion(
        _ region: AtlasRegion,
        forceRefresh: Bool,
        onProgress: @escaping @Sendable (OfflineDownloadProgress) -> Void
    ) async throws {
        for step in 1...5 {
            try Task.checkCancellation()
            try await Task.sleep(for: .milliseconds(60))
            let fraction = Double(step) / 5.0
            onProgress(
                OfflineDownloadProgress(
                    fraction: fraction,
                    completedBytes: Int64(step) * 1_000_000,
                    completedTiles: UInt64(step * 40),
                    expectedResources: 200
                )
            )
        }
    }

    func removeRegion(_ region: AtlasRegion) async throws {}

    func totalStoredPackBytes() async -> Int64 {
        packs.reduce(0) { $0 + $1.bytesOnDisk }
    }

    func storedPacks() async -> [StoredOfflinePackInfo] {
        packs
    }
}

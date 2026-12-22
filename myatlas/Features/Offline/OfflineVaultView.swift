#if os(iOS)
#if canImport(MyAtlasCore)
import MyAtlasCore
#endif
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ExportSharePayload: Identifiable {
    let id = UUID()
    let url: URL
}

struct OfflineVaultView: View {
    @EnvironmentObject private var atlas: AtlasViewModel
    @EnvironmentObject private var networkMonitor: NetworkMonitor
    @Binding var selectedTab: AtlasTab
    @Binding var focusedRegion: RegionFocusRequest?
    @State private var isShowingCatalogSheet = false
    @State private var regionToRemove: AtlasRegion?
    @State private var sharePayload: ExportSharePayload?
    @State private var isExporting = false
    @State private var isShowingImporter = false
    @State private var pendingImportData: Data?
    @State private var importStatusMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if networkMonitor.isOffline {
                    Section {
                        Label(
                            "Offline mode active — downloaded maps work on the Atlas tab",
                            systemImage: "wifi.slash"
                        )
                        .font(.rowSubtitle)
                        .foregroundStyle(Color.atlasInk)
                    }
                }
                regionsSection
                catalogSection
                storageSection
                exportSection
                privacySection
            }
            .textCase(nil)
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden)
            .background(Color.atlasCanvas.ignoresSafeArea())
            .navigationTitle("Offline")
            .sheet(isPresented: $isShowingCatalogSheet) {
                RegionDownloadSheet(currentViewport: nil) { bounds in
                    focusedRegion = RegionFocusRequest(bounds: bounds)
                    selectedTab = .atlas
                }
                .presentationDetents([.medium, .large])
                .presentationBackground(Color.atlasCanvas)
            }
            .sheet(item: $sharePayload) { payload in
                ShareActivitySheet(items: [payload.url])
            }
            .fileImporter(
                isPresented: $isShowingImporter,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                handlePickedBackupFile(result)
            }
            .confirmationDialog(
                "Restore atlas backup",
                isPresented: Binding(
                    get: { pendingImportData != nil },
                    set: { if !$0 { pendingImportData = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Merge with current atlas") {
                    commitImport(merge: true)
                }
                Button("Replace current atlas", role: .destructive) {
                    commitImport(merge: false)
                }
                Button("Cancel", role: .cancel) {
                    pendingImportData = nil
                }
            } message: {
                Text("Merge keeps existing items and adds new ones from the backup. Replace overwrites your current places, entries, and routes.")
            }
            .alert(
                "Remove \"\(regionToRemove?.name ?? "Region")\"?",
                isPresented: Binding(
                    get: { regionToRemove != nil },
                    set: { if !$0 { regionToRemove = nil } }
                )
            ) {
                Button("Remove offline map", role: .destructive) {
                    if let regionToRemove {
                        Task { await atlas.remove(region: regionToRemove) }
                    }
                    regionToRemove = nil
                }
                Button("Cancel", role: .cancel) {
                    regionToRemove = nil
                }
            } message: {
                Text("Your saved places, notes, photos, and voice notes inside this region will stay untouched.")
            }
            .alert(
                "Restore",
                isPresented: Binding(
                    get: { importStatusMessage != nil },
                    set: { if !$0 { importStatusMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) { importStatusMessage = nil }
            } message: {
                Text(importStatusMessage ?? "")
            }
        }
    }

    // MARK: - Sections

    private var regionsSection: some View {
        Section {
            if atlas.regions.isEmpty {
                Text("No offline packs downloaded yet. Download Istanbul or pick any city below to use maps in Airplane Mode.")
                    .font(.rowSubtitle)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(atlas.regions) { region in
                    AdaptiveStack(spacing: 12) {
                        Button {
                            if let bounds = region.bounds {
                                focusedRegion = RegionFocusRequest(bounds: bounds)
                                selectedTab = .atlas
                            }
                        } label: {
                            HStack(spacing: 12) {
                                IconTile(systemImage: "map")
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(region.name)
                                        .font(.rowTitle)
                                        .foregroundStyle(Color.atlasInk)
                                    Text(regionSubtitle(region))
                                        .font(.rowDetail)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        regionControls(for: region)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            regionToRemove = region
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
                        if region.downloadState.isDownloaded {
                            Button {
                                atlas.download(region: region, forceRefresh: true)
                            } label: {
                                Label("Refresh offline pack", systemImage: "arrow.clockwise")
                            }
                            .tint(Color.atlasMoss)
                            .disabled(networkMonitor.isOffline)
                        }
                    }
                    .contextMenu {
                        if let bounds = region.bounds {
                            Button {
                                focusedRegion = RegionFocusRequest(bounds: bounds)
                                selectedTab = .atlas
                            } label: {
                                Label("Show on map", systemImage: "map")
                            }
                        }
                        if region.downloadState.isDownloaded {
                            Button {
                                atlas.download(region: region, forceRefresh: true)
                            } label: {
                                Label("Refresh offline pack", systemImage: "arrow.clockwise")
                            }
                            .disabled(networkMonitor.isOffline)
                        }
                        Button(role: .destructive) {
                            regionToRemove = region
                        } label: {
                            Label("Remove offline map", systemImage: "trash")
                        }
                    }
                }
            }
        } header: {
            Text("Your regions")
        } footer: {
            Text(atlas.mapConfiguration.attributionText)
        }
    }

    private var catalogSection: some View {
        Section("Available to download") {
            let suggestions = atlas.availableCatalogRegions
            if suggestions.isEmpty {
                Text("Every catalog region is already in your atlas")
                    .font(.rowSubtitle)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(suggestions.prefix(6)) { region in
                    AdaptiveStack {
                        Button {
                            if let bounds = region.bounds {
                                focusedRegion = RegionFocusRequest(bounds: bounds)
                                selectedTab = .atlas
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(region.name)
                                    .font(.rowTitle)
                                    .foregroundStyle(Color.atlasInk)
                                Text("\(region.catalogGroup) · about \(region.mapPackageSize.formatted(.byteCount(style: .file)))")
                                    .font(.rowDetail)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        Button("Download") {
                            atlas.download(region: region)
                        }
                        .buttonStyle(.quiet)
                        .disabled(networkMonitor.isOffline)
                        .accessibilityLabel("Download \(region.name)")
                    }
                }
                Button("Browse all \(AtlasCatalog.regions.count) regions") {
                    isShowingCatalogSheet = true
                }
                .frame(minHeight: 44)
            }
        }
    }

    private var storageSection: some View {
        let stats = atlas.summaryStats
        let totalTiles: UInt64 = atlas.regions.compactMap { atlas.downloadedTiles(for: $0) }.reduce(0, +)
        let offlineMapsValue = totalTiles > 0
            ? "\(atlas.actualMapPackBytes.formatted(.byteCount(style: .file))) · \(totalTiles.formatted()) tiles"
            : atlas.actualMapPackBytes.formatted(.byteCount(style: .file))
        let totalOnDeviceBytes = atlas.mediaStorage.totalBytes + atlas.actualMapPackBytes
        return Section {
            storageRow("Saved places", "\(stats.totalPlaces)")
            storageRow("Journal entries", "\(stats.journalEntryCount)")
            storageRow("Photos (\(stats.photoCount))", atlas.mediaStorage.photoBytes.formatted(.byteCount(style: .file)))
            storageRow("Thumbnails", atlas.mediaStorage.thumbnailBytes.formatted(.byteCount(style: .file)))
            storageRow("Voice notes (\(stats.voiceNoteCount))", atlas.mediaStorage.voiceBytes.formatted(.byteCount(style: .file)))
            storageRow("Offline maps", offlineMapsValue)
            storageRow("Total on device", totalOnDeviceBytes.formatted(.byteCount(style: .file)))
        } header: {
            Text("Storage on this device")
        } footer: {
            Text("Offline maps is the space the downloaded map tiles take on disk. Maps keep working with Wi-Fi and cellular off.")
        }
    }

    private func storageRow(_ title: String, _ value: String) -> some View {
        LabeledContent {
            Text(value)
                .font(.figure)
                .foregroundStyle(.secondary)
        } label: {
            Text(title)
        }
    }

    private var exportSection: some View {
        Section {
            Button {
                exportCompleteBackup()
            } label: {
                Label("Export full backup with media", systemImage: "archivebox")
                    .frame(minHeight: 44)
            }
            .disabled(isExporting)

            Button {
                exportMarkdown()
            } label: {
                Label("Export journal as Markdown", systemImage: "doc.text")
                    .frame(minHeight: 44)
            }
            .disabled(isExporting)

            Button {
                exportLightweightJSON()
            } label: {
                Label("Export data as JSON", systemImage: "curlybraces")
                    .frame(minHeight: 44)
            }
            .disabled(isExporting)

            Button {
                exportGPX()
            } label: {
                Label("Export routes and pins as GPX", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                    .frame(minHeight: 44)
            }
            .disabled(isExporting)

            Button {
                isShowingImporter = true
            } label: {
                Label("Restore from backup…", systemImage: "square.and.arrow.down")
                    .frame(minHeight: 44)
            }
            .disabled(isExporting)
        } header: {
            Text("Back up and restore")
        } footer: {
            Text("Your atlas is stored only on this device and is left out of iCloud backups. A full backup includes your photos and voice notes.")
        }
    }

    private var privacySection: some View {
        Section("Privacy") {
            Group {
                Label("No accounts, no cloud sync, no analytics", systemImage: "lock.shield")
                Label("Walks record only when you start one and continue in the background with the iOS location indicator until you stop", systemImage: "location")
                Label("Stored on this device, left out of cloud backups", systemImage: "internaldrive")
            }
            .foregroundStyle(Color.atlasInk)
        }
    }

    // MARK: - Actions & Helpers

    private func exportCompleteBackup() {
        isExporting = true
        Task {
            defer { isExporting = false }
            do {
                let data = try await atlas.buildCompleteBackupData()
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("myatlas-complete-backup.myatlas.json")
                try data.write(to: url, options: .atomic)
                sharePayload = ExportSharePayload(url: url)
            } catch {
                importStatusMessage = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    private func exportLightweightJSON() {
        isExporting = true
        Task {
            defer { isExporting = false }
            do {
                let data = try await atlas.buildJSONExportData()
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("myatlas-backup.json")
                try data.write(to: url, options: .atomic)
                sharePayload = ExportSharePayload(url: url)
            } catch {
                importStatusMessage = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    private func exportMarkdown() {
        isExporting = true
        let snapshot = atlas.makeExportSnapshot()
        Task {
            defer { isExporting = false }
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    let markdown = AtlasExporter.exportMarkdown(snapshot: snapshot)
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("myatlas-journal.md")
                    try Data(markdown.utf8).write(to: url, options: .atomic)
                    return url
                }.value
                sharePayload = ExportSharePayload(url: url)
            } catch {
                importStatusMessage = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    private func exportGPX() {
        isExporting = true
        let routes = atlas.sortedRoutes
        let places = atlas.recentPlaces
        Task {
            defer { isExporting = false }
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    let gpx = AtlasExporter.exportGPX(routes: routes, places: places)
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent("myatlas-tracks.gpx")
                    try Data(gpx.utf8).write(to: url, options: .atomic)
                    return url
                }.value
                sharePayload = ExportSharePayload(url: url)
            } catch {
                importStatusMessage = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    private func handlePickedBackupFile(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            Task {
                do {
                    let data = try await Task.detached(priority: .userInitiated) {
                        let granted = url.startAccessingSecurityScopedResource()
                        defer { if granted { url.stopAccessingSecurityScopedResource() } }
                        return try Data(contentsOf: url)
                    }.value
                    pendingImportData = data
                } catch {
                    importStatusMessage = "Could not read backup file: \(error.localizedDescription)"
                }
            }
        case .failure(let error):
            importStatusMessage = "Could not open file picker: \(error.localizedDescription)"
        }
    }

    private func commitImport(merge: Bool) {
        guard let data = pendingImportData else { return }
        pendingImportData = nil
        Task {
            do {
                let count = try await atlas.importBackup(from: data, merge: merge)
                importStatusMessage = "Restored \(count) place\(count == 1 ? "" : "s") from backup."
            } catch {
                importStatusMessage = "Invalid backup file: \(error.localizedDescription)"
            }
        }
    }

    private func regionSubtitle(_ region: AtlasRegion) -> String {
        switch region.downloadState {
        case .available:
            return "Not downloaded · about \(region.mapPackageSize.formatted(.byteCount(style: .file)))"
        case .downloading(let progress):
            if let detail = atlas.activeDownloadProgress[region.id] {
                return "Downloading · \(Int(detail.fraction * 100))% · \(detail.completedTiles.formatted()) tiles · \(detail.completedBytes.formatted(.byteCount(style: .file)))"
            }
            return "Downloading · \(Int(progress * 100))%"
        case .downloaded:
            var parts: [String] = ["Ready offline"]
            if let bytes = atlas.downloadedBytes(for: region) {
                parts.append(bytes.formatted(.byteCount(style: .file)))
            } else {
                parts.append("about \(region.mapPackageSize.formatted(.byteCount(style: .file)))")
            }
            if let tiles = atlas.downloadedTiles(for: region), tiles > 0 {
                parts.append("\(tiles.formatted()) tiles")
            }
            if atlas.staleRegionSlugs.contains(region.slug) {
                parts.append("Update available")
            }
            return parts.joined(separator: " · ")
        case .failed(let message):
            return "Failed: \(message)"
        }
    }

    @ViewBuilder
    private func regionControls(for region: AtlasRegion) -> some View {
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
                ProgressView(value: progress).frame(width: 48)
                Button("Cancel") {
                    atlas.cancelDownload(for: region)
                }
                .buttonStyle(.quiet)
                .accessibilityLabel("Cancel \(region.name) download")
            }
        case .downloaded:
            HStack(spacing: 4) {
                if atlas.staleRegionSlugs.contains(region.slug) {
                    Button("Update") {
                        atlas.download(region: region, forceRefresh: true)
                    }
                    .buttonStyle(.quiet)
                    .disabled(networkMonitor.isOffline)
                    .accessibilityLabel("Update \(region.name)")
                }
                // No destructive role here: the button only asks, and the confirmation carries the red.
                Button {
                    regionToRemove = region
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(Color.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove \(region.name)")
            }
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

struct ShareActivitySheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
#endif

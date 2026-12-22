#if os(iOS)
#if canImport(MyAtlasCore)
import MyAtlasCore
#endif
import PhotosUI
import SwiftUI
import UIKit

struct PlaceDetailView: View {
    @EnvironmentObject private var atlas: AtlasViewModel
    @EnvironmentObject private var voiceService: VoiceRecorderService
    @Environment(\.dismiss) private var dismiss
    @Environment(\.showPlaceOnMap) private var showPlaceOnMap
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("atlas.mapStyle") private var selectedMapStyleRaw = AtlasMapStyle.auto.rawValue

    let placeID: UUID

    @State private var isShowingEditSheet = false
    @State private var isShowingDeleteConfirmation = false
    @State private var isShowingAddEntrySheet = false
    @State private var editingEntry: JournalEntry?
    @State private var entryToDelete: JournalEntry?
    @State private var attachmentToDelete: PlaceAttachment?
    @State private var selectedPhotoAttachment: PlaceAttachment?
    @State private var pickedPhotoItems: [PhotosPickerItem] = []
    @State private var isLoadingPhotos = false
    @State private var isShowingCamera = false
    @State private var copiedCoordinates = false
    @State private var sharePayload: ExportSharePayload?

    private var place: Place? {
        atlas.places.first { $0.id == placeID }
    }

    private var placeAttachments: [PlaceAttachment] {
        atlas.attachments(for: placeID)
    }

    private var photoAttachments: [PlaceAttachment] {
        placeAttachments.filter { $0.kind == .photo }
    }

    private var voiceAttachments: [PlaceAttachment] {
        placeAttachments.filter { $0.kind == .voice }
    }

    private var journalEntries: [JournalEntry] {
        atlas.entries(for: placeID)
    }

    private var miniMapStyleURL: URL {
        let style = AtlasMapStyle(rawValue: selectedMapStyleRaw) ?? .auto
        return (style.isVectorOfflineCapable ? style : .auto).resolvedStyleURL(for: colorScheme)
    }

    private var isVoiceRecordingActive: Bool {
        voiceService.isRecording || voiceService.isRecordingPaused
    }

    var body: some View {
        Group {
            if let place {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        headerMapCard(place: place)
                        noteCard(place: place)
                        photosSection(place: place)
                        voiceNotesSection(place: place)
                        journalEntriesSection(place: place)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 32)
                }
                .scrollDismissesKeyboard(.interactively)
                .background(Color.atlasCanvas.ignoresSafeArea())
                .navigationTitle(place.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button {
                            atlas.toggleFavorite(for: place)
                        } label: {
                            Image(systemName: place.isFavorite ? "star.fill" : "star")
                                .foregroundStyle(place.isFavorite ? Color.atlasAmber : Color.atlasClay)
                        }
                        .accessibilityLabel(place.isFavorite ? "Remove from favorites" : "Mark as favorite")

                        Button {
                            sharePlaceMarkdown(place)
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("Share place")

                        Menu {
                            Button {
                                showPlaceOnMap(place.id)
                            } label: {
                                Label("Show on map", systemImage: "map")
                            }
                            Button {
                                isShowingEditSheet = true
                            } label: {
                                Label("Edit place", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                isShowingDeleteConfirmation = true
                            } label: {
                                Label("Delete place", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel("More actions")
                    }
                }
                .sheet(isPresented: $isShowingEditSheet) {
                    EditPlaceSheet(place: place)
                }
                .sheet(isPresented: $isShowingAddEntrySheet) {
                    JournalEntryEditorSheet(placeID: place.id, existingEntry: nil)
                }
                .sheet(item: $editingEntry) { entry in
                    JournalEntryEditorSheet(placeID: place.id, existingEntry: entry)
                }
                .sheet(isPresented: $isShowingCamera) {
                    CameraCaptureView { image in
                        Task {
                            let data = await Task.detached(priority: .userInitiated) {
                                image.jpegData(compressionQuality: 0.9)
                            }.value
                            if let data {
                                await atlas.addPhotoAndAwait(data, to: place.id)
                            }
                        }
                    }
                }
                .fullScreenCover(item: $selectedPhotoAttachment) { attachment in
                    FullScreenPhotoViewer(
                        attachments: photoAttachments,
                        initialAttachmentID: attachment.id
                    ) { attachmentToRemove in
                        attachmentToDelete = attachmentToRemove
                    }
                }
                .sheet(item: $sharePayload) { payload in
                    ShareActivitySheet(items: [payload.url])
                }
                .alert(
                    "Delete \"\(place.name)\"?",
                    isPresented: $isShowingDeleteConfirmation
                ) {
                    Button("Delete", role: .destructive) {
                        voiceService.cancelRecording()
                        voiceService.stopPlayback()
                        atlas.delete(place: place)
                        dismiss()
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This permanently removes the place, its journal entries, photos, and voice notes from this device.")
                }
                .alert(
                    "Delete attachment?",
                    isPresented: Binding(
                        get: { attachmentToDelete != nil },
                        set: { if !$0 { attachmentToDelete = nil } }
                    )
                ) {
                    Button("Delete attachment", role: .destructive) {
                        if let attachmentToDelete {
                            if voiceService.playingAttachmentID == attachmentToDelete.id {
                                voiceService.stopPlayback()
                            }
                            atlas.delete(attachment: attachmentToDelete)
                        }
                        attachmentToDelete = nil
                    }
                    Button("Cancel", role: .cancel) {
                        attachmentToDelete = nil
                    }
                } message: {
                    Text("This permanently removes the media file from this device.")
                }
                .alert(
                    "Delete journal entry?",
                    isPresented: Binding(
                        get: { entryToDelete != nil },
                        set: { if !$0 { entryToDelete = nil } }
                    )
                ) {
                    Button("Delete entry", role: .destructive) {
                        if let entryToDelete {
                            atlas.delete(entry: entryToDelete)
                        }
                        entryToDelete = nil
                    }
                    Button("Cancel", role: .cancel) {
                        entryToDelete = nil
                    }
                } message: {
                    Text("This permanently deletes this journal entry.")
                }
            } else {
                ContentUnavailableView("Place removed", systemImage: "mappin.slash")
            }
        }
        .onDisappear {
            guard selectedPhotoAttachment == nil
                && !isShowingEditSheet
                && !isShowingCamera
                && !isShowingAddEntrySheet
                && editingEntry == nil
                && sharePayload == nil
                && !isShowingDeleteConfirmation else {
                return
            }
            voiceService.cancelRecording()
            voiceService.stopPlayback()
        }
    }

    // MARK: - Subviews

    private func headerMapCard(place: Place) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            MapLibreMiniMapView(
                coordinate: place.coordinate,
                category: place.category,
                zoomLevel: 14.0,
                styleURL: miniMapStyleURL,
                isInteractive: false
            )
            .frame(height: 192)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Button {
                    showPlaceOnMap(place.id)
                } label: {
                    Label("Open in map", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.badge)
                        .foregroundStyle(Color.atlasInk)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 32)
                        .floatingChrome(in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(4)
                // Floating map control: capped like the Atlas map chrome so it never covers the map.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }

            VStack(alignment: .leading, spacing: 8) {
                AdaptiveStack(spacing: 8) {
                    CategoryBadge(category: place.category)
                    if let rating = place.rating, rating > 0 {
                        HStack(spacing: 4) {
                            Image(systemName: "star.fill")
                                .font(.symbolCompact)
                                .foregroundStyle(Color.atlasAmber)
                            Text("\(rating)/5")
                                .font(.figure)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Rated \(rating) out of 5")
                    }
                    Spacer()
                    Text(place.visitedAt, format: .dateTime.month(.abbreviated).day().year())
                        .font(.rowDetail)
                        .foregroundStyle(.secondary)
                }

                Text(place.name)
                    .font(.detailTitle)
                    .foregroundStyle(Color.atlasInk)

                Text(place.subtitle)
                    .font(.rowSubtitle)
                    .foregroundStyle(.secondary)

                Button {
                    UIPasteboard.general.string = place.coordinate.formattedString
                    copiedCoordinates = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        copiedCoordinates = false
                    }
                } label: {
                    Label(
                        copiedCoordinates ? "Copied" : place.coordinate.formattedString,
                        systemImage: copiedCoordinates ? "checkmark" : "doc.on.doc"
                    )
                    .font(.coordinate)
                    .foregroundStyle(Color.secondary)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                // Plain style keeps the readout grey; the default style tints it terracotta at low contrast.
                .buttonStyle(.plain)
                .accessibilityLabel("Copy coordinates \(place.coordinate.formattedString)")
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 4)
        }
        .padding(8)
        .cardSurface(cornerRadius: 20)
    }

    private func noteCard(place: Place) -> some View {
        let trimmedNote = place.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return VStack(alignment: .leading, spacing: 8) {
            if !trimmedNote.isEmpty {
                SectionHeading(title: "Field note", actionTitle: "Edit") {
                    isShowingEditSheet = true
                }
                Text(trimmedNote)
                    .font(.bodyText)
                    .foregroundStyle(Color.atlasInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .cardSurface(cornerRadius: 16)
            } else {
                SectionHeading(title: "Field note", actionTitle: "Add") {
                    isShowingEditSheet = true
                }
                Button {
                    isShowingEditSheet = true
                } label: {
                    Text("Add a field note about this place")
                        .font(.rowSubtitle)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .cardSurface(cornerRadius: 16)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func photosSection(place: Place) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            AdaptiveStack {
                Text("Photos (\(photoAttachments.count))")
                    .font(.sectionLabel)
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                HStack(spacing: 12) {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button {
                            isShowingCamera = true
                        } label: {
                            Label("Camera", systemImage: "camera")
                                .font(.rowSubtitle.weight(.medium))
                                .foregroundStyle(Color.atlasClay)
                                .frame(minHeight: 44)
                        }
                    }
                    PhotosPicker(selection: $pickedPhotoItems, maxSelectionCount: 6, matching: .images) {
                        Label("Add", systemImage: "plus")
                            .font(.rowSubtitle.weight(.medium))
                            .foregroundStyle(Color.atlasClay)
                            .frame(minHeight: 44)
                    }
                    .onChange(of: pickedPhotoItems) {
                        Task {
                            isLoadingPhotos = true
                            defer { isLoadingPhotos = false }
                            for item in pickedPhotoItems {
                                if let data = try? await item.loadTransferable(type: Data.self) {
                                    await atlas.addPhotoAndAwait(data, to: place.id)
                                }
                            }
                            pickedPhotoItems = []
                        }
                    }
                }
            }

            if isLoadingPhotos {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Adding photos…")
                        .font(.note)
                        .foregroundStyle(.secondary)
                }
            }

            if photoAttachments.isEmpty && !isLoadingPhotos {
                Text("Add photos from your library or camera")
                    .font(.rowSubtitle)
                    .foregroundStyle(.secondary)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardSurface(cornerRadius: 16)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                    ForEach(photoAttachments) { attachment in
                        Button {
                            selectedPhotoAttachment = attachment
                        } label: {
                            AttachmentThumbnailView(attachment: attachment, cornerRadius: 12)
                                .frame(height: 104)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                attachmentToDelete = attachment
                            } label: {
                                Label("Delete photo", systemImage: "trash")
                            }
                        }
                        .accessibilityAction(named: "Delete photo") {
                            attachmentToDelete = attachment
                        }
                        .accessibilityLabel("Open photo added \(attachment.createdAt.formatted(date: .abbreviated, time: .shortened))")
                    }
                }
            }
        }
    }

    private func voiceNotesSection(place: Place) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            AdaptiveStack {
                Text("Voice notes (\(voiceAttachments.count))")
                    .font(.sectionLabel)
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if isVoiceRecordingActive {
                    AdaptiveStack(spacing: 12) {
                        if voiceService.isRecordingPaused {
                            Button("Resume") {
                                voiceService.resumeRecording()
                            }
                            .font(.rowSubtitle.weight(.medium))
                            .foregroundStyle(Color.atlasClay)
                            .frame(minHeight: 44)
                        }

                        Button("Stop and save") {
                            if let result = voiceService.stopRecording() {
                                Task {
                                    await atlas.addVoiceNote(from: result.url, duration: result.duration, to: place.id)
                                    try? FileManager.default.removeItem(at: result.url)
                                }
                            }
                        }
                        .font(.rowSubtitle.weight(.medium))
                        .foregroundStyle(Color.atlasClay)
                        .frame(minHeight: 44)

                        Button("Cancel", role: .destructive) {
                            voiceService.cancelRecording()
                        }
                        .font(.rowSubtitle)
                        .frame(minHeight: 44)
                    }
                } else {
                    Button {
                        Task { _ = await voiceService.startRecording() }
                    } label: {
                        Label("Record", systemImage: "mic")
                            .font(.rowSubtitle.weight(.medium))
                            .foregroundStyle(Color.atlasClay)
                            .frame(minHeight: 44)
                    }
                }
            }

            if isVoiceRecordingActive {
                VStack(alignment: .leading, spacing: 8) {
                    AdaptiveStack {
                        Label(
                            voiceService.isRecordingPaused ? "Recording paused" : "Recording",
                            systemImage: voiceService.isRecordingPaused ? "pause.circle" : "waveform"
                        )
                            .font(.rowTitle)
                            .foregroundStyle(Color.atlasClay)
                        Spacer()
                        Text(VoiceRecorderService.formattedDuration(voiceService.recordingDuration))
                            .font(.figure)
                    }
                    WaveformBarStrip(samples: voiceService.meterSamples, tint: Color.atlasClay)
                        .frame(height: 24)
                }
                .padding(16)
                .cardSurface(cornerRadius: 16)
            }

            if let voiceError = voiceService.errorMessage {
                Text(voiceError)
                    .font(.note)
                    .foregroundStyle(Color.atlasClay)
            }

            if voiceAttachments.isEmpty && !isVoiceRecordingActive {
                Text("Record a sound or a spoken note, even offline")
                    .font(.rowSubtitle)
                    .foregroundStyle(.secondary)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardSurface(cornerRadius: 16)
            } else {
                ForEach(voiceAttachments) { attachment in
                    VoiceAttachmentRow(attachment: attachment) {
                        attachmentToDelete = attachment
                    }
                }
            }
        }
    }

    private func journalEntriesSection(place: Place) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeading(title: "Journal entries (\(journalEntries.count))", actionTitle: "Add entry") {
                isShowingAddEntrySheet = true
            }

            if journalEntries.isEmpty {
                Text("Add an entry to keep a dated log of this place")
                    .font(.rowSubtitle)
                    .foregroundStyle(.secondary)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardSurface(cornerRadius: 16)
            } else {
                ForEach(journalEntries) { entry in
                    VStack(alignment: .leading, spacing: 8) {
                        AdaptiveStack(spacing: 8) {
                            if let title = entry.title, !title.isEmpty {
                                Text(title)
                                    .font(.rowTitle)
                                    .foregroundStyle(Color.atlasInk)
                            }
                            Spacer()
                            Text(entry.createdAt, format: .dateTime.month(.abbreviated).day().hour().minute())
                                .font(.rowDetail)
                                .foregroundStyle(.secondary)

                            Menu {
                                Button {
                                    editingEntry = entry
                                } label: {
                                    Label("Edit entry", systemImage: "pencil")
                                }
                                Button(role: .destructive) {
                                    entryToDelete = entry
                                } label: {
                                    Label("Delete entry", systemImage: "trash")
                                }
                            } label: {
                                MoreMenuLabel()
                            }
                            .plainMenuLabel()
                            .accessibilityLabel("Entry actions")
                        }

                        Text(entry.body)
                            .font(.bodyText)
                            .foregroundStyle(Color.atlasInk)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardSurface(cornerRadius: 16)
                    .contextMenu {
                        Button {
                            editingEntry = entry
                        } label: {
                            Label("Edit entry", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            entryToDelete = entry
                        } label: {
                            Label("Delete entry", systemImage: "trash")
                        }
                    }
                    .accessibilityAction(named: "Edit entry") {
                        editingEntry = entry
                    }
                    .accessibilityAction(named: "Delete entry") {
                        entryToDelete = entry
                    }
                }
            }
        }
    }

    private func sharePlaceMarkdown(_ place: Place) {
        let entries = journalEntries
        let attachments = placeAttachments
        let filename = "\(AtlasExporter.sanitizedExportFilename(place.name, fallback: "place-memory")).md"
        Task {
            let url = await Task.detached(priority: .userInitiated) {
                let md = AtlasExporter.exportSinglePlaceMarkdown(
                    place: place,
                    entries: entries,
                    attachments: attachments
                )
                let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
                try? Data(md.utf8).write(to: tempURL, options: .atomic)
                return tempURL
            }.value
            sharePayload = ExportSharePayload(url: url)
        }
    }
}

private struct VoiceAttachmentRow: View {
    @EnvironmentObject private var atlas: AtlasViewModel
    @EnvironmentObject private var voiceService: VoiceRecorderService
    let attachment: PlaceAttachment
    let onRequestDelete: () -> Void

    private var isActive: Bool {
        voiceService.playingAttachmentID == attachment.id
    }

    var body: some View {
        AdaptiveStack(spacing: 12) {
            Button {
                if let url = atlas.voiceFileURL(for: attachment) {
                    voiceService.togglePlayback(url: url, attachmentID: attachment.id)
                }
            } label: {
                Image(systemName: isActive && voiceService.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.symbolLarge)
                    .foregroundStyle(Color.atlasClay)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(isActive && voiceService.isPlaying ? "Pause voice note" : "Play voice note")

            VStack(alignment: .leading, spacing: 4) {
                Text(attachment.createdAt, format: .dateTime.month(.abbreviated).day().hour().minute())
                    .font(.rowTitle)
                    .foregroundStyle(Color.atlasInk)
                if isActive, voiceService.playbackDuration > 0 {
                    Slider(
                        value: Binding(
                            get: { min(max(0, voiceService.playbackCurrentTime), voiceService.playbackDuration) },
                            set: { voiceService.seek(to: $0) }
                        ),
                        in: 0...voiceService.playbackDuration
                    )
                    .tint(Color.atlasClay)
                    .accessibilityLabel("Playback position")

                    Text("\(VoiceRecorderService.formattedDuration(voiceService.playbackCurrentTime)) / \(VoiceRecorderService.formattedDuration(voiceService.playbackDuration))")
                        .font(.figure)
                        .foregroundStyle(.secondary)
                } else {
                    Text(VoiceRecorderService.formattedDuration(attachment.durationSeconds ?? 0))
                        .font(.figure)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            // Asks first, so no destructive role and no red until the confirmation.
            Button(action: onRequestDelete) {
                Image(systemName: "trash")
                    .foregroundStyle(Color.secondary)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Delete voice note")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .cardSurface(cornerRadius: 16)
    }
}

private struct FullScreenPhotoViewer: View {
    @EnvironmentObject private var atlas: AtlasViewModel
    @Environment(\.dismiss) private var dismiss
    let attachments: [PlaceAttachment]
    let initialAttachmentID: UUID
    let onRequestDelete: (PlaceAttachment) -> Void

    @State private var currentAttachmentID: UUID
    @State private var sharePayload: ExportSharePayload?

    init(
        attachments: [PlaceAttachment],
        initialAttachmentID: UUID,
        onRequestDelete: @escaping (PlaceAttachment) -> Void
    ) {
        self.attachments = attachments
        self.initialAttachmentID = initialAttachmentID
        self.onRequestDelete = onRequestDelete
        _currentAttachmentID = State(initialValue: initialAttachmentID)
    }

    private var currentIndex: Int {
        attachments.firstIndex(where: { $0.id == currentAttachmentID }) ?? 0
    }

    private var currentAttachment: PlaceAttachment? {
        attachments.first(where: { $0.id == currentAttachmentID }) ?? attachments.first
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                TabView(selection: $currentAttachmentID) {
                    ForEach(attachments) { attachment in
                        ZoomablePhotoSlide(attachment: attachment)
                            .tag(attachment.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .automatic))
                .ignoresSafeArea()
            }
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .tint(.white)
                }
                if attachments.count > 1 {
                    ToolbarItem(placement: .principal) {
                        Text("\(currentIndex + 1) of \(attachments.count)")
                            .font(.figure)
                            .foregroundStyle(.white)
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        shareCurrentPhoto()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .tint(.white)
                    .disabled(currentAttachment == nil)
                    .accessibilityLabel("Share photo")

                    Button(role: .destructive) {
                        if let currentAttachment {
                            dismiss()
                            onRequestDelete(currentAttachment)
                        }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .tint(.red)
                    .disabled(currentAttachment == nil)
                    .accessibilityLabel("Delete photo")
                }
            }
            .sheet(item: $sharePayload) { payload in
                ShareActivitySheet(items: [payload.url])
            }
        }
    }

    private func shareCurrentPhoto() {
        guard let attachment = currentAttachment else { return }
        let filename = "myatlas-photo-\(attachment.id.uuidString.prefix(8).lowercased()).jpg"
        Task {
            guard let image = await atlas.loadFullPhotoImage(for: attachment) else { return }
            let url: URL? = await Task.detached(priority: .userInitiated) {
                guard let data = image.jpegData(compressionQuality: 0.92) else { return nil }
                let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
                do {
                    try data.write(to: tempURL, options: .atomic)
                    return tempURL
                } catch {
                    return nil
                }
            }.value
            if let url {
                sharePayload = ExportSharePayload(url: url)
            }
        }
    }
}

private struct ZoomablePhotoSlide: View {
    @EnvironmentObject private var atlas: AtlasViewModel
    let attachment: PlaceAttachment

    @State private var fullImage: UIImage?
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black
                if let fullImage {
                    let magnification = MagnifyGesture()
                        .onChanged { value in
                            scale = min(max(lastScale * value.magnification, 1.0), 4.0)
                        }
                        .onEnded { _ in
                            if scale <= 1.02 {
                                withAnimation(.easeOut(duration: 0.2)) {
                                    resetZoom()
                                }
                            } else {
                                scale = min(max(scale, 1.0), 4.0)
                                lastScale = scale
                                offset = clampedOffset(offset, in: proxy.size, scale: scale)
                                lastOffset = offset
                            }
                        }

                    let pan = DragGesture()
                        .onChanged { value in
                            let proposed = CGSize(
                                width: lastOffset.width + value.translation.width,
                                height: lastOffset.height + value.translation.height
                            )
                            offset = clampedOffset(proposed, in: proxy.size, scale: scale)
                        }
                        .onEnded { _ in
                            lastOffset = offset
                        }

                    Image(uiImage: fullImage)
                        .resizable()
                        .scaledToFit()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .scaleEffect(scale)
                        .offset(offset)
                        .onTapGesture(count: 2) {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                if scale > 1.05 {
                                    resetZoom()
                                } else {
                                    scale = 2.5
                                    lastScale = 2.5
                                    offset = .zero
                                    lastOffset = .zero
                                }
                            }
                        }
                        .simultaneousGesture(magnification)
                        .gesture(pan, including: scale > 1.0 ? .all : .none)
                } else {
                    ProgressView().tint(.white)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .task(id: attachment.id) {
            fullImage = await atlas.loadFullPhotoImage(for: attachment)
        }
        .onDisappear {
            resetZoom()
        }
    }

    private func resetZoom() {
        scale = 1.0
        lastScale = 1.0
        offset = .zero
        lastOffset = .zero
    }

    private func clampedOffset(_ proposed: CGSize, in size: CGSize, scale: CGFloat) -> CGSize {
        let maxX = max(0, (size.width * (scale - 1.0)) / 2.0)
        let maxY = max(0, (size.height * (scale - 1.0)) / 2.0)
        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }
}

/// The actions every saved place offers wherever it is listed: map, favorite, edit, delete.
/// Use inside a `Menu` or `.contextMenu`.
struct PlaceActionButtons: View {
    @EnvironmentObject private var atlas: AtlasViewModel
    @Environment(\.showPlaceOnMap) private var showPlaceOnMap

    let place: Place
    var includesShowOnMap = true
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        if includesShowOnMap {
            Button {
                showPlaceOnMap(place.id)
            } label: {
                Label("Show on map", systemImage: "map")
            }
        }
        Button {
            atlas.toggleFavorite(for: place)
        } label: {
            Label(place.isFavorite ? "Remove from favorites" : "Add to favorites", systemImage: place.isFavorite ? "star.slash" : "star")
        }
        Button(action: onEdit) {
            Label("Edit place", systemImage: "pencil")
        }
        Divider()
        Button(role: .destructive, action: onDelete) {
            Label("Delete place", systemImage: "trash")
        }
    }
}

/// Hosts the edit sheet and delete confirmation for places managed from a list.
struct PlaceManagementModifier: ViewModifier {
    @EnvironmentObject private var atlas: AtlasViewModel
    @Binding var placeToEdit: Place?
    @Binding var placeToDelete: Place?
    var onDeleted: ((Place) -> Void)?

    func body(content: Content) -> some View {
        content
            .sheet(item: $placeToEdit) { place in
                EditPlaceSheet(place: place)
            }
            // An alert, not a confirmation dialog: on iOS 26 and later a dialog becomes a popover
            // anchored to the whole list, pointing nowhere near the row being deleted.
            .alert(
                "Delete \"\(placeToDelete?.name ?? "place")\"?",
                isPresented: Binding(
                    get: { placeToDelete != nil },
                    set: { if !$0 { placeToDelete = nil } }
                ),
                presenting: placeToDelete
            ) { place in
                Button("Delete", role: .destructive) {
                    atlas.delete(place: place)
                    onDeleted?(place)
                    placeToDelete = nil
                }
                Button("Cancel", role: .cancel) {
                    placeToDelete = nil
                }
            } message: { _ in
                Text("This permanently removes the place, its journal entries, photos, and voice notes from this device.")
            }
    }
}

extension View {
    func placeManagement(
        placeToEdit: Binding<Place?>,
        placeToDelete: Binding<Place?>,
        onDeleted: ((Place) -> Void)? = nil
    ) -> some View {
        modifier(PlaceManagementModifier(placeToEdit: placeToEdit, placeToDelete: placeToDelete, onDeleted: onDeleted))
    }
}

struct EditPlaceSheet: View {
    @EnvironmentObject private var atlas: AtlasViewModel
    @EnvironmentObject private var locationService: LocationService
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("atlas.mapStyle") private var selectedMapStyleRaw = AtlasMapStyle.auto.rawValue

    let place: Place

    @State private var name: String
    @State private var subtitle: String
    @State private var note: String
    @State private var category: PlaceCategory
    @State private var isFavorite: Bool
    @State private var rating: Int
    @State private var visitedAt: Date
    @State private var latitude: Double
    @State private var longitude: Double
    @State private var showManualCoordinates = false

    private var miniMapStyleURL: URL {
        let style = AtlasMapStyle(rawValue: selectedMapStyleRaw) ?? .auto
        return (style.isVectorOfflineCapable ? style : .auto).resolvedStyleURL(for: colorScheme)
    }

    private var clampedLatitude: Double {
        latitude.isFinite ? min(90, max(-90, latitude)) : 0
    }

    private var clampedLongitude: Double {
        longitude.isFinite ? min(180, max(-180, longitude)) : 0
    }

    init(place: Place) {
        self.place = place
        _name = State(initialValue: place.name)
        _subtitle = State(initialValue: place.subtitle)
        _note = State(initialValue: place.note ?? "")
        _category = State(initialValue: place.category)
        _isFavorite = State(initialValue: place.isFavorite)
        _rating = State(initialValue: place.rating ?? 0)
        _visitedAt = State(initialValue: place.visitedAt)
        _latitude = State(initialValue: place.latitude)
        _longitude = State(initialValue: place.longitude)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    MapLibreMiniMapView(
                        coordinate: Coordinate(latitude: clampedLatitude, longitude: clampedLongitude),
                        category: category,
                        zoomLevel: 14.0,
                        styleURL: miniMapStyleURL,
                        isInteractive: true
                    ) { coord in
                        latitude = min(90, max(-90, coord.latitude))
                        longitude = min(180, max(-180, coord.longitude))
                    }
                    .frame(height: 152)
                    // Full bleed: the section's own rounded corners clip the map, so radii stay nested.
                    .listRowInsets(EdgeInsets())

                    Button {
                        Task {
                            if let coord = await locationService.requestCurrentCoordinate() {
                                latitude = min(90, max(-90, coord.latitude))
                                longitude = min(180, max(-180, coord.longitude))
                            }
                        }
                    } label: {
                        // Icon and text laid out by hand: at accessibility sizes a Label here clipped its title.
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: "location")
                                .accessibilityHidden(true)
                            Text(locationService.isRequestingLocation ? "Locating…" : "Use my location")
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.borderless)
                    .disabled(locationService.isRequestingLocation)

                    if let locationError = locationService.locationErrorMessage {
                        Text(locationError)
                            .font(.note)
                            .foregroundStyle(Color.atlasClay)
                    }

                    DisclosureGroup(isExpanded: $showManualCoordinates) {
                        HStack {
                            Text("Latitude")
                            Spacer()
                            TextField("Latitude", value: $latitude, format: .number.precision(.fractionLength(4)))
                                .keyboardType(.numbersAndPunctuation)
                                .multilineTextAlignment(.trailing)
                                .onChange(of: latitude) { _, newValue in
                                    if !newValue.isFinite { latitude = 0 }
                                    latitude = min(90, max(-90, latitude))
                                }
                        }
                        HStack {
                            Text("Longitude")
                            Spacer()
                            TextField("Longitude", value: $longitude, format: .number.precision(.fractionLength(4)))
                                .keyboardType(.numbersAndPunctuation)
                                .multilineTextAlignment(.trailing)
                                .onChange(of: longitude) { _, newValue in
                                    if !newValue.isFinite { longitude = 0 }
                                    longitude = min(180, max(-180, longitude))
                                }
                        }
                    } label: {
                        LabeledContent("Coordinates") {
                            Text(Coordinate(latitude: clampedLatitude, longitude: clampedLongitude).formattedString)
                                .font(.coordinate)
                        }
                    }
                } header: {
                    Text("Location")
                } footer: {
                    Text("Tap the map to move the pin, use GPS, or enter coordinates offline")
                }

                Section("Details") {
                    TextField("Name", text: $name)
                    TextField("City or region", text: $subtitle)
                    Picker("Category", selection: $category) {
                        ForEach(PlaceCategory.allCases) { item in
                            Label(item.displayName, systemImage: item.systemImage).tag(item)
                        }
                    }
                    Toggle("Favorite", isOn: $isFavorite)
                        .tint(Color.atlasAmber)
                    DatePicker("Visited", selection: $visitedAt, displayedComponents: [.date, .hourAndMinute])
                    StarRatingControl(rating: $rating)
                }

                Section("Note") {
                    TextField("Note", text: $note, axis: .vertical)
                        .lineLimit(3...8)
                }
            }
            .textCase(nil)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Edit place")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var updated = place
                        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        let cleanSubtitle = subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
                        updated.name = cleanName.isEmpty ? place.name : cleanName
                        updated.subtitle = cleanSubtitle.isEmpty ? place.subtitle : cleanSubtitle
                        updated.latitude = clampedLatitude
                        updated.longitude = clampedLongitude
                        updated.category = category
                        updated.isFavorite = isFavorite
                        updated.rating = rating > 0 ? rating : nil
                        updated.visitedAt = visitedAt
                        updated.note = cleanNote.isEmpty ? nil : cleanNote
                        atlas.update(place: updated)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

private struct JournalEntryEditorSheet: View {
    @EnvironmentObject private var atlas: AtlasViewModel
    @Environment(\.dismiss) private var dismiss

    let placeID: UUID
    let existingEntry: JournalEntry?

    @State private var title: String
    @State private var bodyText: String

    init(placeID: UUID, existingEntry: JournalEntry?) {
        self.placeID = placeID
        self.existingEntry = existingEntry
        _title = State(initialValue: existingEntry?.title ?? "")
        _bodyText = State(initialValue: existingEntry?.body ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Entry") {
                    TextField("Title (optional)", text: $title)
                    TextField("Write what happened here…", text: $bodyText, axis: .vertical)
                        .lineLimit(4...10)
                }
            }
            .textCase(nil)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(existingEntry == nil ? "New entry" : "Edit entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existingEntry == nil ? "Add" : "Save") {
                        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        let cleanBody = bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if var updated = existingEntry {
                            updated.title = cleanTitle.isEmpty ? nil : cleanTitle
                            updated.body = cleanBody
                            atlas.update(entry: updated)
                        } else {
                            let entry = JournalEntry(
                                placeID: placeID,
                                title: cleanTitle.isEmpty ? nil : cleanTitle,
                                body: cleanBody
                            )
                            atlas.add(entry: entry)
                        }
                        dismiss()
                    }
                    .disabled(bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
#endif

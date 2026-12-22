#if os(iOS)
#if canImport(MyAtlasCore)
import MyAtlasCore
#endif
import SwiftUI
import UIKit

/// Switches horizontal layouts to vertical at accessibility text sizes while preserving view identity.
struct AdaptiveStack<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var alignment: HorizontalAlignment = .leading
    var verticalAlignment: VerticalAlignment = .center
    var spacing: CGFloat?
    @ViewBuilder var content: Content

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: alignment, spacing: spacing))
            : AnyLayout(HStackLayout(spacing: spacing))
        layout { content }
    }
}

/// Applies adaptive floating chrome that respects Reduce Transparency and Increase Contrast.
/// Uses Liquid Glass on iOS 26+ and a material/surface fallback everywhere else.
struct FloatingChromeModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let shape: S
    var isInteractive: Bool = false

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), !reduceTransparency && contrast != .increased {
            content
                .glassEffect(isInteractive ? .regular.interactive() : .regular, in: shape)
                .overlay(shape.strokeBorder(Color.atlasHairline.opacity(0.6), lineWidth: 0.5))
        } else {
            fallbackChrome(content: content)
        }
        #else
        fallbackChrome(content: content)
        #endif
    }

    @ViewBuilder
    private func fallbackChrome(content: Content) -> some View {
        let fillStyle = reduceTransparency ? AnyShapeStyle(Color.atlasSurface) : AnyShapeStyle(.regularMaterial)
        let borderColor = contrast == .increased ? Color.atlasContrastBorder : Color.atlasHairline
        let borderWidth: CGFloat = contrast == .increased ? 1.5 : 1

        content
            .background(shape.fill(fillStyle))
            .overlay(shape.strokeBorder(borderColor, lineWidth: borderWidth))
    }
}

extension View {
    func floatingChrome<S: InsettableShape>(in shape: S, interactive: Bool = false) -> some View {
        modifier(FloatingChromeModifier(shape: shape, isInteractive: interactive))
    }

    func cardSurface(cornerRadius: CGFloat = 16) -> some View {
        modifier(CardSurfaceModifier(cornerRadius: cornerRadius))
    }
}

/// Floating map compass: the needle counter-rotates with the camera heading and tilts with its pitch.
/// Tapping it resets the map to north.
struct AtlasCompassButton: View {
    let heading: Double
    var pitch: CGFloat = 0
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var normalizedHeading: Int {
        let wrapped = (heading.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return Int(wrapped.rounded())
    }

    var body: some View {
        Button(action: action) {
            compassDial
                .frame(width: 44, height: 44)
                .floatingChrome(in: Circle(), interactive: true)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityLabel("Reset map to north")
        .accessibilityValue("\(normalizedHeading) degrees")
        .accessibilityIdentifier("atlas-compass-button")
    }

    private var compassDial: some View {
        ZStack {
            Circle()
                .strokeBorder(Color.atlasHairline, lineWidth: 1)
                .frame(width: 30, height: 30)
            Capsule()
                .fill(Color.atlasInk.opacity(0.35))
                .frame(width: 1.5, height: 4)
                .offset(y: -13.5)
            ZStack {
                CompassNeedle(pointsNorth: true)
                    .fill(Color.atlasClay)
                CompassNeedle(pointsNorth: false)
                    .fill(Color.atlasInk.opacity(0.35))
                Circle()
                    .fill(Color.atlasSurface)
                    .frame(width: 3, height: 3)
            }
            .frame(width: 20, height: 20)
            .rotationEffect(.degrees(-heading))
            .rotation3DEffect(
                .degrees(reduceMotion ? 0 : min(35, Double(pitch)) * 0.6),
                axis: (x: 1, y: 0, z: 0)
            )
        }
        .accessibilityHidden(true)
    }
}

/// One half of the compass needle: a narrow triangle from the pivot to the north or south tip.
private struct CompassNeedle: Shape {
    let pointsNorth: Bool

    func path(in rect: CGRect) -> Path {
        let midX = rect.midX
        let midY = rect.midY
        let halfWidth = rect.width * 0.17
        let tipY = pointsNorth ? rect.minY : rect.maxY
        var path = Path()
        path.move(to: CGPoint(x: midX, y: tipY))
        path.addLine(to: CGPoint(x: midX + halfWidth, y: midY))
        path.addLine(to: CGPoint(x: midX - halfWidth, y: midY))
        path.closeSubpath()
        return path
    }
}

private struct CardSurfaceModifier: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(Color.atlasSurface, in: shape)
            .overlay(
                shape.strokeBorder(
                    contrast == .increased ? Color.atlasContrastBorder : Color.atlasHairline,
                    lineWidth: contrast == .increased ? 1.5 : 1
                )
            )
    }
}

/// Compact secondary action: ink label on the neutral field fill.
/// One style for every small in-card action (Download, Show on map, Pause) so they read as a set.
struct QuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.badge)
            .lineLimit(1)
            .foregroundStyle(Color.atlasInk)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(Color.atlasFieldFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
            .frame(minHeight: 44)
            .contentShape(.rect)
    }
}

extension ButtonStyle where Self == QuietButtonStyle {
    static var quiet: QuietButtonStyle { QuietButtonStyle() }
}

/// The ellipsis that opens a row's actions menu. Grey like the other row glyphs, with a 44pt target.
struct MoreMenuLabel: View {
    var body: some View {
        Image(systemName: "ellipsis")
            .font(.symbol)
            .foregroundStyle(.secondary)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
    }
}

extension Menu {
    /// Keeps the menu label in its own colors instead of the app accent.
    @MainActor
    func plainMenuLabel() -> some View {
        menuStyle(.button).buttonStyle(.plain)
    }
}

/// Section header with optional interactive action button (>= 44 pt hit target).
struct SectionHeading: View {
    let title: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(.sectionLabel)
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.rowSubtitle.weight(.medium))
                    .foregroundStyle(Color.atlasClay)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            } else if let actionTitle {
                Text(actionTitle)
                    .font(.rowSubtitle.weight(.medium))
                    .foregroundStyle(Color.atlasClay)
            }
        }
    }
}

/// Neutral rounded icon tile with continuous corners that scales with Dynamic Type.
/// The glyph takes the secondary text color; color belongs to the map pins, not the chrome.
struct IconTile: View {
    let systemImage: String
    @ScaledMetric(relativeTo: .body) private var scaledSize: CGFloat = 40
    var baseSize: CGFloat = 40

    private var resolvedSize: CGFloat {
        min(max(baseSize, scaledSize * (baseSize / 40)), 56)
    }

    init(systemImage: String, size: CGFloat = 40) {
        self.systemImage = systemImage
        self.baseSize = size
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Image(systemName: systemImage)
            .font(.symbol)
            .foregroundStyle(.secondary)
            .frame(width: resolvedSize, height: resolvedSize)
            .background(Color.atlasFieldFill, in: shape)
            .accessibilityHidden(true)
    }
}

/// Category label: a color dot that matches the map pin, plus the name, so meaning is never color alone.
struct CategoryBadge: View {
    let category: PlaceCategory

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(category.tintColor)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(category.displayName)
                .font(.badge)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Accessible 1–5 star rating control with >= 44pt targets and VoiceOver adjustable support.
struct StarRatingControl: View {
    @Binding var rating: Int

    var body: some View {
        AdaptiveStack(spacing: 8) {
            Text("Rating")
                .font(.bodyText)
            Spacer()
            HStack(spacing: 4) {
                ForEach(1...5, id: \.self) { star in
                    Button {
                        rating = (rating == star) ? 0 : star
                    } label: {
                        Image(systemName: star <= rating ? "star.fill" : "star")
                            .font(.symbol)
                            .foregroundStyle(star <= rating ? Color.atlasAmber : .secondary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityHidden(true)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rating")
        .accessibilityValue(rating == 0 ? "Unrated" : "\(rating) out of 5 stars")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                rating = min(5, rating + 1)
            case .decrement:
                rating = max(0, rating - 1)
            @unknown default:
                break
            }
        }
    }
}

/// Compact stat tile for History: a figure and its label, nothing else.
struct StatTile: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.statFigure)
                .foregroundStyle(Color.atlasInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(title)
                .font(.note)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .cardSurface(cornerRadius: 16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(value)")
    }
}

/// Loads and displays a downsampled photo attachment thumbnail asynchronously off the main thread.
struct AttachmentThumbnailView: View {
    @EnvironmentObject private var atlas: AtlasViewModel
    let attachment: PlaceAttachment
    var cornerRadius: CGFloat = 12

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(Color.atlasMist)
                    .overlay {
                        Image(systemName: "photo")
                            .font(.symbol)
                            .foregroundStyle(.secondary)
                    }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: attachment.id) {
            image = await atlas.loadThumbnailImage(for: attachment)
        }
    }
}

/// Shareable plain-text/UTF-8 file wrapper for SwiftUI `ShareLink`.
struct ExportedTextItem: Transferable {
    let filename: String
    let content: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .plainText) { item in
            Data(item.content.utf8)
        }
        .suggestedFileName { $0.filename }
    }
}

struct ExportedDataItem: Transferable {
    let filename: String
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { item in
            item.data
        }
        .suggestedFileName { $0.filename }
    }
}

/// Formats distances consistently across routes and places.
enum DistanceFormatting {
    static func string(forMeters meters: Double) -> String {
        guard meters.isFinite else { return "0 m" }
        if meters < 1000 {
            return "\(Int(max(0, meters).rounded())) m"
        }
        return String(format: "%.1f km", meters / 1000.0)
    }

    /// Formats a running pace as `m:ss /km`.
    static func paceString(secondsPerKm: Double) -> String {
        guard secondsPerKm.isFinite, secondsPerKm > 0 else { return "--:-- /km" }
        let clamped = min(secondsPerKm, 5999)
        let total = Int(clamped.rounded())
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d /km", mins, secs)
    }

    /// Formats cumulative elevation gain as `+N m`.
    static func elevationString(meters: Double) -> String {
        guard meters.isFinite else { return "+0 m" }
        return "+\(Int(max(0, meters).rounded())) m"
    }
}
#endif

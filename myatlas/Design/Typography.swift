#if os(iOS)
import SwiftUI

/// Role-based Dynamic Type scale.
/// Every style derives from a system text style so text scales up to AX5 and honors Bold Text.
/// Hierarchy comes from size and color. Weights stay at regular and medium, with semibold
/// reserved for the one primary action on a screen.
extension Font {
    // MARK: Titles

    /// Wordmark and editorial titles, set in the serif like a notebook heading.
    static let atlasDisplay = Font.system(.title, design: .serif).weight(.medium)
    /// Detail screen headline: the place name.
    static let detailTitle = Font.system(.title2, design: .serif).weight(.medium)
    /// Toolbar or sheet header title.
    static let toolbarTitle = Font.headline

    // MARK: Lists & Cards

    /// Main title line of a row or card.
    static let rowTitle = Font.body.weight(.medium)
    /// Secondary line of a row or card.
    static let rowSubtitle = Font.subheadline
    /// Trailing timestamp or metric label.
    static let rowDetail = Font.footnote
    /// Section label above grouped content, in sentence case.
    static let sectionLabel = Font.subheadline.weight(.medium)

    // MARK: Reading

    /// Primary reading copy for notes and journal entries.
    static let bodyText = Font.body
    /// Supporting footer or metadata copy.
    static let note = Font.footnote

    // MARK: Controls & Identifiers

    /// Primary action label, the only semibold text on a screen.
    static let buttonLabel = Font.body.weight(.semibold)
    /// Chip, compact button and status text.
    static let badge = Font.footnote.weight(.medium)

    // MARK: Figures

    /// Readout for measurements: coordinates, distances, durations, sizes and counts.
    /// Tabular digits keep columns of numbers steady without switching to a typewriter face.
    static let figure = Font.footnote.monospacedDigit()
    /// Coordinates use the same readout as every other measurement.
    static let coordinate = figure
    /// Large figure on a stat tile.
    static let statFigure = Font.title2.weight(.medium).monospacedDigit()

    // MARK: Symbols

    /// Standalone symbol in floating controls.
    static let symbolLarge = Font.title3
    /// Standard symbol inside buttons and rows.
    static let symbol = Font.body
    /// Compact symbol next to small text.
    static let symbolCompact = Font.footnote.weight(.medium)
}
#endif

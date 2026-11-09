import CoreGraphics
import SwiftUI

/// One spacing scale for the whole app, on a 4 point base (docs/pm/spacing-audit.md).
/// Screens use `gutter` at their sides; boxes and cards use `card` on all four inner sides so content never sits on an
/// edge and the space above and below matches the space at the sides.
enum Space {
    /// 4: hairline gaps inside a control (icon to label).
    static let xs: CGFloat = 4
    /// 8: title to body text, buttons to the safe area.
    static let s: CGFloat = 8
    /// 12: between stacked rows or buttons, dots to buttons.
    static let m: CGFloat = 12
    /// 16: inner padding of every card and box, on all four sides.
    static let card: CGFloat = 16
    /// 16: a screen's side margin. Boxes, buttons, the wordmark and Skip all line up on it.
    static let gutter: CGFloat = 16
    /// 24: between a box and the heading below it, and between sections.
    static let section: CGFloat = 24
    /// iPad: the widest a screen's column of cards and text gets (a regular-width window): 960 pt fills a 13-inch
    /// iPad in portrait; an 11-inch or mini window is narrower, so there the column is the window less `iPadMargin`.
    /// Wider than any iPhone, so the column never changes an iPhone layout.
    static let readableWidth: CGFloat = 960
    /// iPad: the column of the grid and list pages (Garden, Badges, Visitors, Shed): wider, so a 13-inch in landscape
    /// gets more cards a row instead of longer cards.
    static let readableWide: CGFloat = 1240
    /// iPad: a column at least this wide takes one more card a row (`GridColumns.count`, `wide`).
    static let wideColumn: CGFloat = 1100
    /// iPad: the widest a card over the game or Home gets (win, rest and break cards, the nudge).
    static let readableCard: CGFloat = 760
    /// iPad: the puzzle's column (flower, clue, tiles and keyboard).
    static let readableGame: CGFloat = 860
    /// iPad: the least room kept at each side of the column (the iPhone gutter is 16).
    static let iPadMargin: CGFloat = 32
}

/// iPad scale (owner, 2026-11-09: "this needs to be bigger but should work the same"). In a regular-width window the
/// whole app draws about 1.35 x larger with the same layout and behaviour:
/// - text and every `@ScaledMetric` (icons, key heights, tile sizes) through the system's own Dynamic Type: the
///   reader's size is moved three steps up (Large, the default, draws as xxxLarge, about 1.35 x), never past xxxLarge,
///   so a reader who already chose a larger size still gets at least that. The accessibility sizes are left exactly as
///   the reader set them (their layouts and audits are the iPhone's).
/// - fixed art sizes (the hero flower, the plant stage, badge art) read `\.uiScale` (1.35 in regular width, 1 else).
/// Compact width (every iPhone, Slide Over, narrow Split View) keeps the reader's size and a scale of 1: unchanged.
enum IPadScale {
    static let factor: CGFloat = 1.35
    static let typeSteps = 3

    static func typeSize(_ size: DynamicTypeSize, regular: Bool) -> DynamicTypeSize {
        guard regular, !size.isAccessibilitySize else { return size }
        let all = DynamicTypeSize.allCases
        guard let i = all.firstIndex(of: size), let top = all.firstIndex(of: .xxxLarge) else { return size }
        return all[min(i + typeSteps, top)]
    }
}

private struct UIScaleKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }

extension EnvironmentValues {
    /// iPad scale for fixed art sizes: `IPadScale.factor` in a regular-width window, 1 otherwise (see `IPadScale`).
    var uiScale: CGFloat {
        get { self[UIScaleKey.self] }
        set { self[UIScaleKey.self] = newValue }
    }
}

/// Applied once at the root (and on full-screen covers, which start their own hierarchy): see `IPadScale`.
struct IPadScaleRoot: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        let regular = sizeClass == .regular
        content
            .environment(\.dynamicTypeSize, IPadScale.typeSize(typeSize, regular: regular))
            .environment(\.uiScale, regular ? IPadScale.factor : 1)
    }
}

/// iPad: a screen's content as one centred column no wider than `Space.readableWidth` (and `Space.iPadMargin` clear of
/// each side), in a regular-width window only. The backgrounds and scroll views stay full width.
/// Compact width (every iPhone, iPad Slide Over and narrow Split View) gets nil frames and no padding: unchanged.
struct ReadableColumn: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass
    var maxWidth: CGFloat = Space.readableWidth

    func body(content: Content) -> some View {
        let regular = sizeClass == .regular
        content
            .frame(maxWidth: regular ? maxWidth : nil)
            .padding(.horizontal, regular ? Space.iPadMargin - Space.gutter : 0)
            .frame(maxWidth: regular ? .infinity : nil)
    }
}

/// iPad: the same readable column for a `Form` (Settings), by widening its side content margins in a regular-width
/// window; the grouped background still fills the screen. Compact width keeps the system margins (nil).
struct ReadableFormMargins: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, sizeClass == .regular ? max(Space.iPadMargin, (width - Space.readableWidth) / 2) : nil,
                            for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// iPad: a scroll view's content at least as tall as the scroll view, pinned to the top and filling it, so a short page
/// (Home) uses the whole screen: its stretchy parts (the Explore tiles, each with its own cap) take the room instead of
/// leaving empty bands above and below a centred block (owner, 2026-11-09: no empty lower half). A taller page scrolls
/// as before. Compact width: no minimum height (unchanged).
struct CentredWhenShort: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass
    let height: CGFloat
    /// The content's own (unstretched) height: the page fills the screen while it fits; a taller page keeps its height
    /// and scrolls. Measured on a hidden copy so the stretched content does not feed back into the decision.
    @State private var contentHeight: CGFloat = 0

    func body(content: Content) -> some View {
        let fits = sizeClass == .regular && height > 0 && contentHeight <= height + 0.5
        content
            .background {
                content.fixedSize(horizontal: false, vertical: true).hidden().accessibilityHidden(true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .frame(height: fits ? height : nil, alignment: .top)
    }
}

/// iPad: a solid navigation bar in the page colour, so a scrolled page never runs under the title (the Shed's
/// "Garden Shed" sat on the Play button and a half-faded line when scrolled). Compact width: the system bar as before.
struct IPadBarBackground: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass

    func body(content: Content) -> some View {
        if sizeClass == .regular {
            content
                .toolbarBackground(Color.appBackground, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
        } else {
            content
        }
    }
}

extension View {
    /// See `IPadBarBackground`.
    func iPadBarBackground() -> some View { modifier(IPadBarBackground()) }

    /// See `IPadScaleRoot`.
    func iPadScaleRoot() -> some View { modifier(IPadScaleRoot()) }

    /// See `ReadableFormMargins`.
    func readableFormMargins() -> some View { modifier(ReadableFormMargins()) }

    /// See `ReadableColumn`.
    func readableColumn(_ maxWidth: CGFloat = Space.readableWidth) -> some View { modifier(ReadableColumn(maxWidth: maxWidth)) }

    /// See `CentredWhenShort`.
    func centredWhenShort(_ height: CGFloat) -> some View { modifier(CentredWhenShort(height: height)) }
}

/// How many columns a card grid has at a text size, so every word keeps a whole line (owner rule: every word fits at
/// every text size; no capped type, no shrinking, no ViewThatFits). Chosen from the size category alone, so it is the
/// same on every run and TextFitLayoutTests can measure the longest word against the cell the view really draws.
/// The views and the test share `textWidth`, so a change to a grid's padding is measured too.
enum GridColumns {
    enum Grid: CaseIterable {
        /// My Garden plant cards (`PlantCard`).
        case garden
        /// The Badges shelf.
        case badges
        /// The Shed's pot cards.
        case shedPots
        /// The repot sheet's pot tiles.
        case repotTiles
        /// The repot sheet's soil chips.
        case soilChips
        /// The Visitors' book weather stickers.
        case stickers
    }

    /// `regular`: an iPad in a regular-width window, where the grid sits in the 960 pt `Space.readableWidth` column
    /// and the text is drawn at up to xxxLarge (`IPadScale`). Plant and badge cards take three columns (a cell about
    /// 300 pt wide on a 13-inch, 208 on a mini), pots three (212 on a mini), stickers four (153 on a mini): every
    /// cell is wider than the iPhone cell measured for xxxLarge in TextFitLayoutTests (179, 182, 115 pt), so every word still keeps a whole line. `width` (the measured column) adds cards a row
    /// while each keeps at least `regularCell` (`regularCount`). Compact: unchanged.
    static func count(_ grid: Grid, for size: DynamicTypeSize, regular: Bool = false, width: CGFloat = 0) -> Int {
        switch grid {
        case .garden:
            // iPad: as many 200 pt cards as fit, three to five (five on a 13-inch in landscape: two full rows a level).
            return size.isAccessibilitySize ? 1 : (regular ? regularCount(grid, width: width, most: 5) : 2)
        case .badges:
            return size.isAccessibilitySize ? 1 : (regular ? regularCount(grid, width: width, most: 4) : 2)
        case .shedPots, .repotTiles:
            return size.isAccessibilitySize ? 1 : (regular ? regularCount(grid, width: width, most: 4) : (size <= .large ? 4 : 2))
        case .soilChips:
            // "Compost" beside its dot does not fit a quarter of the row even at the default size.
            return size >= .accessibility3 ? 1 : 2
        case .stickers:
            return size >= .accessibility4 ? 1 : (size.isAccessibilitySize ? 2 : (regular || size < .xLarge ? 4 : 3))
        }
    }

    /// iPad: how many cells of at least `regularCell` fit a column `width` wide (gutters included), from three to `most`
    /// (three until the width is known). 200 pt is wider than any iPhone cell measured for xxxLarge in TextFitLayoutTests.
    static let regularCell: CGFloat = 200
    static func regularCount(_ grid: Grid, width: CGFloat, most: Int) -> Int {
        guard width > 0 else { return 3 }
        let fit = Int((width - 2 * Space.gutter + spacing(grid)) / (regularCell + spacing(grid)))
        return min(most, max(3, fit))
    }

    /// The gap between two cells in a row.
    static func spacing(_ grid: Grid) -> CGFloat {
        switch grid {
        case .garden, .badges, .stickers: return Space.m
        case .shedPots: return 6
        case .repotTiles, .soilChips: return 8
        }
    }

    /// One column at the accessibility sizes: a pot card or tile is a row, the pot beside its words.
    static func isRow(_ grid: Grid, for size: DynamicTypeSize) -> Bool {
        (grid == .shedPots || grid == .repotTiles) && count(grid, for: size) == 1
    }

    // A pot row's pieces (one column): side padding, the pot art's width and the gap to the words.
    static let rowPadding: CGFloat = 12
    static func rowArt(_ grid: Grid) -> CGFloat { grid == .shedPots ? 60 : 48 }
    static let rowGap: CGFloat = 12
    /// Room kept at a row's trailing edge for the check badge in its corner, so the words never run under it.
    static let rowBadge: CGFloat = 20
    /// A cell's side padding when it is not a row.
    static func cellPadding(_ grid: Grid) -> CGFloat {
        switch grid {
        case .garden, .badges: return Space.m
        case .shedPots, .repotTiles: return 4
        case .soilChips: return 6
        case .stickers: return 0
        }
    }
    /// The soil chip's dot and its gap to the word.
    static let soilDot: CGFloat = 10
    static let soilDotGap: CGFloat = 6

    /// The width the words in one cell get on a screen `screen` points wide (the grid sits inside the screen gutters).
    static func textWidth(_ grid: Grid, screen: CGFloat, size: DynamicTypeSize) -> CGFloat {
        let columns = CGFloat(count(grid, for: size))
        let cell = (screen - 2 * Space.gutter - spacing(grid) * (columns - 1)) / columns
        if isRow(grid, for: size) { return cell - 2 * rowPadding - rowBadge - rowArt(grid) - rowGap }
        let beside = grid == .soilChips ? soilDot + soilDotGap : 0
        return cell - 2 * cellPadding(grid) - beside
    }

    /// Splits items into rows of this grid's column count (for an eager `Grid`, whose rows share one height).
    static func rows<T>(_ items: [T], _ grid: Grid, for size: DynamicTypeSize, regular: Bool = false, width: CGFloat = 0) -> [[T]] {
        let n = count(grid, for: size, regular: regular, width: width)
        return stride(from: 0, to: items.count, by: n).map { Array(items[$0..<min($0 + n, items.count)]) }
    }
}

import SwiftUI

/// The Garden Shed (design-preview/shed-visitors/shed-v2, direction B): the shed scene with the points bar,
/// a grid of tool tiles that open a tool sheet, then the pots. Quiet Garden shows no points, prices or upgrades.
struct ShedView: View {
    @Environment(AppModel.self) private var app
    @Environment(GameRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var selected: ShedToolPick?
    @State private var justUpgraded: (tool: ToolID, tier: Int)?
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// iPad: the column's width, for three tool cards a row when there is room.
    @State private var columnWidth: CGFloat = 0
    /// iPad: the scroll area's height, for the scene's cap in landscape.
    @State private var viewHeight: CGFloat = 0

    /// iPad landscape (owner review M3): the scene takes at most 42 % of the screen's height, so the tools show; only when
    /// the whole scene would be taller than that. nil otherwise (iPhone and iPad portrait unchanged).
    private var sceneCap: CGFloat? {
        guard sizeClass == .regular, viewHeight > 0, columnWidth > 0 else { return nil }
        let natural = (columnWidth - 2 * Space.gutter) / ShedHeader.sceneAspect
        let cap = viewHeight * 0.42
        return natural > cap ? cap : nil
    }

    private var reduceMotion: Bool { systemReduceMotion || app.settings.reduceMotionOverride }

    var body: some View {
        let inv = app.inventory
        let points = app.profile?.shedPoints ?? 0
        let quiet = !ShedPolicy.showsUpgrades(quietGarden: app.settings.quietGarden)
        // iPad (regular width): wide cards, two to a row, three when the column is wide (13-inch landscape).
        let columns = sizeClass == .regular
            ? Array(repeating: GridItem(.flexible(), spacing: 12), count: typeSize.isAccessibilitySize ? 1 : (columnWidth >= Space.wideColumn ? 3 : 2))
            : typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.flexible(), spacing: 10), GridItem(.flexible())]
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ShedHeader(points: points, quiet: quiet, play: { router.go(.butterfly) }, sceneCap: sceneCap)
                if app.showsWeatherHelpers { ShedWeatherSection().padding(.top, 6) }
                sectionHeader(ShedCopy.toolsTitle, ShedCopy.toolsSubtitle).padding(.top, 6)
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(ShedTool.order, id: \.self) { tool in
                        ToolTile(tool: tool, tier: inv.tier(of: tool), points: points, quiet: quiet) { selected = ShedToolPick(tool: tool) }
                    }
                }
                ShedPotsSection(stats: app.potStats, hasPlus: app.hasPlusForPots, users: { pot in
                    app.plantsUsing(pot).map { $0.nickname.isEmpty ? $0.name : $0.nickname }
                }, record: { !app.recordEarnedPots().isEmpty }, packPots: app.visiblePackPots())
                .padding(.top, 6)
                // 13 and up: the Seasons shelf may show the price. Never for under 13, unknown age or Quiet Garden.
                if ShedSeasonsShelf.isShown(ageBand: app.settings.ageBand, quietGarden: app.settings.quietGarden,
                                            live: app.entitlements.packIsLive(PackCatalog.frostLantern.id)) {
                    ShedSeasonsShelf(pack: PackCatalog.frostLantern).padding(.top, 10)
                }
                ShedSponsoredSection()             // G4b: 13 and up without Plus only; nothing at all otherwise
            }
            .padding(.horizontal, Space.gutter).padding(.top, Space.xs).padding(.bottom, 40)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { if sizeClass == .regular { columnWidth = $0 } }
            .readableColumn(Space.readableWide)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if sizeClass == .regular { viewHeight = $0 } }
        .background(Color.appBackground.ignoresSafeArea())
        .navigationTitle("Garden Shed")
        .navigationBarTitleDisplayMode(.inline)
        .iPadBarBackground()
        .sheet(item: $selected) { pick in
            ToolSheet(tool: pick.tool) { tool, tier in justUpgraded = (tool, tier) }.environment(app)
        }
        .overlay {
            if let up = justUpgraded {
                UpgradeCard(tool: up.tool, tier: up.tier, reduceMotion: reduceMotion) { justUpgraded = nil }
            }
        }
        .onAppear { app.syncToolUnlocks(); app.receiveWeatherKitIfDue() }
    }

    private func sectionHeader(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased()).font(Theme.font(.footnote, weight: .heavy)).tracking(1.2).foregroundStyle(Color.secondaryText)
                .accessibilityLabel(title).accessibilityAddTraits(.isHeader)
            Text(subtitle).font(Theme.font(.subheadline)).foregroundStyle(Color.secondaryText)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(GameRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var launchCounted = false

    var body: some View {
        @Bindable var router = router
        Group {
            if app.onboarding.isComplete { mainStack(router: $router.path) } else { OnboardingView() }
        }
        // The badge moment and the return cue are modal while they show: what they cover is hidden from VoiceOver.
        .accessibilityHidden(app.shownBadge != nil || app.adFormats.cue != .hidden)
        .overlay {
            if let level = Self.uiTestCelebrate {
                // UI tests: one still frame of a burst over the screen, for the accessibility audit.
                PetalConfettiView(level: level, origin: .fromTop(260), seed: 3, freezeAt: level.duration * 0.35)
                    .ignoresSafeArea().accessibilityIdentifier("petalConfetti")
            }
        }
        .overlay { BadgeMomentHost() }
        .safeAreaInset(edge: .top) {
            if app.storeDegraded {
                Text(AppModel.degradedStoreMessage)
                    .font(Theme.font(.footnote, weight: .semibold)).multilineTextAlignment(.center)
                    .padding(10).frame(maxWidth: .infinity).background(Color.appBackground.opacity(0.95))
                    .accessibilityIdentifier("degraded-store-banner")
            }
        }
        .overlay { AppOpenCueHost() }                        // G4b: the return cue covers everything while it is up
        .modifier(PromotedPurchaseHost())
        .tint(Color.successText)
        .onChange(of: scenePhase == .active, initial: true) { _, active in
            // One count per foreground launch, for the rating prompt's new-user threshold.
            if active, !launchCounted {
                launchCounted = true
                ReviewRequestPolicy().noteLaunch()
            }
        }
    }

    /// `-uitest-celebrate=<level>` (small, medium, large, calm, reduceMotion) draws that burst over the app.
    private static let uiTestCelebrate: CelebrationLevel? = ProcessInfo.processInfo.arguments
        .first { $0.hasPrefix("-uitest-celebrate=") }
        .flatMap { CelebrationLevel(rawValue: String($0.dropFirst("-uitest-celebrate=".count))) }
        .flatMap { $0 == .badge || $0 == .intro ? nil : $0 }

    private func mainStack(router path: Binding<[GameRoute]>) -> some View {
        NavigationStack(path: path) {
            HomeView()
                // The stack's pages need it themselves (GameView does too). The return cue is modal too: what it
                // covers on Home is hidden from VoiceOver while it is up.
                .accessibilityHidden(app.shownBadge != nil || app.adFormats.cue != .hidden)
                .navigationDestination(for: GameRoute.self) { route in
                    switch route {
                    case .garden: GardenView()
                    case .game(let daily, let level): GameView(daily: daily, level: level)
                    case .plant(let id): PlantDetailView(plantId: id)
                    case .butterfly: ButterflyView()
                    case .visitors: VisitorsView()
                    case .shed: ShedView()
                    case .badges: BadgesView()
                    case .plus: PlusView()
                    case .seasons: SeasonsView()
                    case .settings: SettingsView()
                    case .levelMap: LevelMapView()
                    case .visitorsBook: VisitorsBookView()
                    }
                }
        }
        // No ad of any kind while the Plus or Seasons page is the current screen (Plus flow review, AdBlock.paywall).
        .onChange(of: path.wrappedValue, initial: true) { _, p in app.adOnPaywall = p.last == .plus || p.last == .seasons }
    }
}

/// A purchase started on the App Store page: the grown-up question where needed, Apple's sheet, then the result in an
/// alert. It waits for a free screen, changes no page and touches no round (`PromotedPurchase` holds the rules).
private struct PromotedPurchaseHost: ViewModifier {
    @Environment(AppModel.self) private var app
    @State private var gate: ParentalGate.Challenge?
    @State private var gatePassed = false
    @State private var notice: PromotedPurchase.Notice?
    @State private var showsNotice = false

    private var store: EntitlementService { app.entitlements }

    /// Whatever can turn a waiting purchase into one to act on.
    private struct Trigger: Equatable { var id: String?; var loaded, onboarded, active: Bool; var age: AgeBand? }

    func body(content: Content) -> some View {
        content
            // It opened the app like a link does: no return cue and no app-open ad this time.
            .onChange(of: store.pendingIntentProductID, initial: true) { _, id in if id != nil { app.noteAdLinkLaunch() } }
            .task(id: Trigger(id: store.pendingIntentProductID, loaded: store.hasLoaded, onboarded: app.onboarding.isComplete,
                              active: app.promotedPurchaseActive, age: app.settings.ageBand)) { await start() }
            .sheet(item: $gate, onDismiss: gateClosed) { challenge in
                ParentalGateSheet(challenge: challenge, onPass: { gatePassed = true; gate = nil }, onCancel: { gate = nil })
            }
            .alert(notice?.title ?? "", isPresented: $showsNotice, presenting: notice) { _ in
                Button(PromotedPurchase.close) {}
            } message: { n in
                if let message = n.message { Text(message) }
            }
            .onChange(of: showsNotice) { _, shown in if !shown { app.promotedPurchaseActive = false } }
    }

    private func step() -> PromotedPurchase.Step? {
        store.pendingIntentProductID.map {
            PromotedPurchase.step(productID: $0, onboardingComplete: app.onboarding.isComplete, ageBand: app.settings.ageBand, state: store.state)
        }
    }

    /// Acts on the waiting purchase once the store has answered and the screen is free.
    private func start() async {
        guard store.hasLoaded, !app.promotedPurchaseActive, let first = step(), first != .wait else { return }
        if first == .ignore { store.takeIntent(); return }
        guard await screenIsFree(), !app.promotedPurchaseActive, let step = step(), step != .wait else { return }
        app.promotedPurchaseActive = true
        if step == .askGrownUp {
            gatePassed = false
            gate = ParentalGate.challenge(seed: UInt64(Date().timeIntervalSince1970))
        } else { act(on: step) }
    }

    /// The question went away: answered, cancelled or swiped down. Only an answer goes on, with the newest purchase.
    private func gateClosed() {
        guard gatePassed, let step = step() else {
            store.takeIntent()
            app.promotedPurchaseActive = false
            return
        }
        gatePassed = false
        act(on: step == .askGrownUp ? .buy : step)
    }

    /// The purchase leaves the waiting place here, so it cannot start twice and a later one is kept for after it.
    private func act(on step: PromotedPurchase.Step) {
        guard let id = store.takeIntent(), step == .buy || step == .alreadyOwned else { app.promotedPurchaseActive = false; return }
        if step == .alreadyOwned { show(PromotedPurchase.ownedNotice(productID: id)); return }
        let hadPlus = store.state.hasPlus
        Task {
            let outcome = await store.purchase(productID: id)
            if outcome == .success { app.updateSyncFlag(); app.syncGlasshouse() }      // as the Plus and Seasons pages do
            let result = PromotedPurchase.notice(productID: id, outcome: outcome, hadPlus: hadPlus, state: store.state,
                                                 seesAds: PlusEntry.seesAds(ageBand: app.settings.ageBand),
                                                 syncNeedsRestart: app.syncNeedsRestart)
            guard let result else { app.promotedPurchaseActive = false; return }
            _ = await screenIsFree()
            show(result)
        }
    }

    private func show(_ n: PromotedPurchase.Notice) { notice = n; showsNotice = true }

    /// Waits until the screen has been free for two looks in a row, so a sheet that follows another is not met halfway.
    /// False when the wait was cancelled. The presented controllers cannot be observed, hence the looks.
    private func screenIsFree() async -> Bool {
        var looks = 0
        while looks < 2 {
            looks = PromotedPurchase.screenIsFree(app.promotedPurchaseScreen) ? looks + 1 : 0
            if looks < 2 { try? await Task.sleep(for: .milliseconds(300)) }
            if Task.isCancelled { return false }
        }
        return true
    }
}

/// Temporary placeholder while the remaining screens are built.
struct ComingSoonView: View {
    let title: String
    var body: some View {
        VStack(spacing: 12) {
            FlowerView(petals: 8).frame(height: 140)
            Text("Coming soon").font(Theme.font(.title3, weight: .bold))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appBackground.ignoresSafeArea())
    }
}

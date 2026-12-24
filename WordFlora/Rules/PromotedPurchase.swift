import Foundation

/// A purchase the player started on the App Store page (a promoted in-app purchase). Pure rules: what to do with it,
/// when it may show, and what the player reads after it. `PromotedPurchaseHost` (RootView) acts on them.
enum PromotedPurchase {
    /// The only products accepted from the App Store page. The subscriptions are never offered.
    static let productIDs: Set<String> = [PlusPlan.lifetimeID, PackCatalog.frostLantern.productID]

    enum Step: Equatable { case wait, askGrownUp, buy, alreadyOwned, ignore }

    static func step(productID: String, onboardingComplete: Bool, ageBand: AgeBand?, state: EntitlementState) -> Step {
        guard productIDs.contains(productID) else { return .ignore }
        guard onboardingComplete else { return .wait }
        // The product itself, not Plus: a subscriber may still buy Plus once.
        if state.activeProductIDs.contains(productID) { return .alreadyOwned }
        return ParentalGate.isRequired(ageBand: ageBand) ? .askGrownUp : .buy
    }

    // MARK: When it may show

    /// What is on screen before the grown-up question, Apple's sheet or the result shows.
    struct Screen: Equatable {
        var onboarding = false
        /// Any presented controller (our sheets, a full-screen ad, the consent form), or the app is not active.
        var sheetUp = false
        /// The return cue, or an ad being set up or shown.
        var adUp = false
        var badgeMoment = false
        /// Another purchase or a restore is running.
        var transacting = false
    }

    static func screenIsFree(_ s: Screen) -> Bool {
        !s.onboarding && !s.sheetUp && !s.adUp && !s.badgeMoment && !s.transacting
    }

    // MARK: What the player reads

    struct Notice: Equatable { var title: String; var message: String? }

    static let close = "OK"
    /// The product never loaded, so nothing was bought: no word of a charge.
    static let plusNotLoaded = "Couldn't reach the App Store. Try again from the Plus page."
    /// Names no page: with no product the Seasons row may be hidden.
    static let packNotLoaded = "Couldn't reach the App Store. Try again in a little while."

    /// The result, in the Plus and Seasons pages' own words; nil after a cancel. `hadPlus` is from before the purchase,
    /// `state` from after it.
    static func notice(productID: String, outcome: EntitlementService.PurchaseOutcome, hadPlus: Bool, state: EntitlementState,
                       seesAds: Bool, syncNeedsRestart: Bool) -> Notice? {
        if let pack = PackCatalog.pack(productID: productID) {
            switch outcome {
            case .success: return Notice(title: pack.name, message: PackCatalog.Copy.welcome)
            case .pending: return Notice(title: pack.name, message: PackCatalog.Copy.pending)
            case .awaitingApproval: return Notice(title: pack.name, message: PackCatalog.Copy.awaitingApproval)
            case .failed: return Notice(title: pack.name, message: PackCatalog.Copy.failed)
            case .notLoaded: return Notice(title: pack.name, message: packNotLoaded)
            case .cancelled: return nil
            }
        }
        let title = PlusPlan.lifetimeName
        switch outcome {
        case .success:
            var line = hadPlus ? PaywallCopy.nowForGood : PaywallCopy.justOn(adsWereOn: seesAds, syncNeedsRestart: syncNeedsRestart)
            if state.paysTwice { line += " " + PaywallCopy.paysTwice }
            return Notice(title: title, message: line)
        case .pending: return Notice(title: title, message: PaywallCopy.pendingSlow)
        case .awaitingApproval: return Notice(title: title, message: PaywallCopy.awaitingApproval)
        case .failed: return Notice(title: title, message: PaywallCopy.failed)
        case .notLoaded: return Notice(title: title, message: plusNotLoaded)
        case .cancelled: return nil
        }
    }

    /// The one line for something already owned.
    static func ownedNotice(productID: String) -> Notice {
        if let pack = PackCatalog.pack(productID: productID) { return Notice(title: pack.name, message: PackCatalog.Copy.ownedLine) }
        return Notice(title: PaywallCopy.ownedLifetime, message: nil)
    }

    /// Every line the alert can show, for the copy checks.
    static var allLines: [String] {
        let outcomes: [EntitlementService.PurchaseOutcome] = [.success, .pending, .awaitingApproval, .failed, .notLoaded]
        let twice = EntitlementState(activeProductIDs: [PlusPlan.lifetimeID, PlusPlan.yearly.productID])
        var notices = productIDs.sorted().map(ownedNotice)
        for id in productIDs.sorted() {
            for o in outcomes {
                for (hadPlus, state) in [(false, EntitlementState()), (true, twice)] {
                    notices += [notice(productID: id, outcome: o, hadPlus: hadPlus, state: state, seesAds: true, syncNeedsRestart: true)]
                        .compactMap { $0 }
                }
            }
        }
        return [close] + notices.flatMap { [$0.title] + [$0.message].compactMap { $0 } }
    }
}

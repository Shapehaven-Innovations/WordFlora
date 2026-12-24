import StoreKit
import StoreKitTest
import XCTest
@testable import WordFlora

/// A purchase started on the App Store page: what is accepted, when it may show, what the player reads after it, and
/// that it is never lost, bought twice or met by an ad.
@MainActor
final class PromotedPurchaseTests: XCTestCase {
    private let plus = "plus_lifetime", pack = "pack_frost_lantern"
    private let free = EntitlementState()
    private let bands: [AgeBand?] = [nil, .under13, .thirteenPlus, .eighteenPlus]

    private func step(_ id: String, onboarded: Bool = true, _ band: AgeBand?, _ state: EntitlementState) -> PromotedPurchase.Step {
        PromotedPurchase.step(productID: id, onboardingComplete: onboarded, ageBand: band, state: state)
    }

    // MARK: The step

    func testOnlyPlusAndThePackAreAccepted() {
        XCTAssertEqual(PromotedPurchase.productIDs, ["plus_lifetime", "pack_frost_lantern"])
        for id in ["plus_yearly", "plus_monthly", "something_else", ""] {
            for band in bands {
                for onboarded in [true, false] { XCTAssertEqual(step(id, onboarded: onboarded, band, free), .ignore, id) }
            }
        }
    }

    func testItWaitsForOnboardingAtEveryAge() {
        let owned = EntitlementState(activeProductIDs: [plus, pack])
        for id in [plus, pack] {
            for band in bands {
                XCTAssertEqual(step(id, onboarded: false, band, free), .wait)
                XCTAssertEqual(step(id, onboarded: false, band, owned), .wait)
            }
        }
    }

    func testUnderThirteenAndUnknownAgeAskAGrownUpFirst() {
        for id in [plus, pack] {
            XCTAssertEqual(step(id, .under13, free), .askGrownUp)
            XCTAssertEqual(step(id, nil, free), .askGrownUp)
            XCTAssertEqual(step(id, .thirteenPlus, free), .buy)
            XCTAssertEqual(step(id, .eighteenPlus, free), .buy)
        }
    }

    func testWhatIsOwnedIsNotSoldAgain() {
        for band in bands {
            XCTAssertEqual(step(plus, band, EntitlementState(activeProductIDs: [plus])), .alreadyOwned)
            XCTAssertEqual(step(pack, band, EntitlementState(activeProductIDs: [pack])), .alreadyOwned)
        }
        // One does not include the other, and a subscription is not the one-time purchase.
        XCTAssertEqual(step(plus, .eighteenPlus, EntitlementState(activeProductIDs: [pack])), .buy)
        XCTAssertEqual(step(pack, .eighteenPlus, EntitlementState(activeProductIDs: [plus])), .buy)
        XCTAssertEqual(step(plus, .eighteenPlus, EntitlementState(activeProductIDs: ["plus_yearly"])), .buy)
        XCTAssertEqual(step(plus, .under13, EntitlementState(activeProductIDs: ["plus_monthly"])), .askGrownUp)
    }

    // MARK: When the screen is free

    func testItShowsOnlyOnAFreeScreen() {
        XCTAssertTrue(PromotedPurchase.screenIsFree(.init()))
        XCTAssertFalse(PromotedPurchase.screenIsFree(.init(onboarding: true)))
        XCTAssertFalse(PromotedPurchase.screenIsFree(.init(sheetUp: true)))
        XCTAssertFalse(PromotedPurchase.screenIsFree(.init(adUp: true)))
        XCTAssertFalse(PromotedPurchase.screenIsFree(.init(badgeMoment: true)))
        XCTAssertFalse(PromotedPurchase.screenIsFree(.init(transacting: true)), "one purchase or restore at a time")
    }

    // MARK: What the player reads

    private func notice(_ id: String, _ outcome: EntitlementService.PurchaseOutcome, hadPlus: Bool = false,
                        _ state: EntitlementState = .init(), seesAds: Bool = true) -> PromotedPurchase.Notice? {
        PromotedPurchase.notice(productID: id, outcome: outcome, hadPlus: hadPlus, state: state, seesAds: seesAds, syncNeedsRestart: false)
    }

    func testTheResultUsesTheExistingLines() {
        let on = EntitlementState(activeProductIDs: [plus])
        XCTAssertEqual(notice(plus, .success, on), .init(title: "WordFlora Plus", message: PaywallCopy.justOn(adsWereOn: true, syncNeedsRestart: false)))
        XCTAssertEqual(notice(plus, .success, on, seesAds: false)?.message, PaywallCopy.justOn(adsWereOn: false, syncNeedsRestart: false))
        XCTAssertEqual(notice(plus, .pending)?.message, PaywallCopy.pendingSlow)
        XCTAssertEqual(notice(plus, .awaitingApproval)?.message, PaywallCopy.awaitingApproval)
        XCTAssertEqual(notice(plus, .failed)?.message, PaywallCopy.failed)
        XCTAssertEqual(notice(pack, .success), .init(title: "Frost & Lantern", message: PackCatalog.Copy.welcome))
        XCTAssertEqual(notice(pack, .pending)?.message, PackCatalog.Copy.pending)
        XCTAssertEqual(notice(pack, .awaitingApproval)?.message, PackCatalog.Copy.awaitingApproval)
        XCTAssertEqual(notice(pack, .failed)?.message, PackCatalog.Copy.failed)
        for id in [plus, pack] { XCTAssertNil(notice(id, .cancelled), "a cancel says nothing") }
    }

    /// Nothing was bought, so nothing about a charge.
    func testAProductThatNeverLoadedHasItsOwnLine() {
        XCTAssertEqual(notice(plus, .notLoaded), .init(title: "WordFlora Plus", message: "Couldn't reach the App Store. Try again from the Plus page."))
        XCTAssertEqual(notice(pack, .notLoaded), .init(title: "Frost & Lantern", message: "Couldn't reach the App Store. Try again from the Seasons page."))
        for id in [plus, pack] { XCTAssertTrue(PromotedPurchase.allLines.contains(notice(id, .notLoaded)?.message ?? "none")) }
    }

    func testASubscriberWhoNowPaysTwiceIsToldSo() {
        let both = EntitlementState(activeProductIDs: [plus, "plus_yearly"])
        XCTAssertEqual(notice(plus, .success, hadPlus: true, both)?.message, PaywallCopy.nowForGood + " " + PaywallCopy.paysTwice)
        let ending = EntitlementState(activeProductIDs: [plus, "plus_yearly"], subscriptionRenews: false)
        XCTAssertEqual(notice(plus, .success, hadPlus: true, ending)?.message, PaywallCopy.nowForGood)
        XCTAssertEqual(notice(pack, .success, hadPlus: true, both)?.message, PackCatalog.Copy.welcome, "said about Plus only")
    }

    func testOwnedIsOneCalmLine() {
        XCTAssertEqual(PromotedPurchase.ownedNotice(productID: plus), .init(title: PaywallCopy.ownedLifetime, message: nil))
        XCTAssertEqual(PromotedPurchase.ownedNotice(productID: pack), .init(title: "Frost & Lantern", message: PackCatalog.Copy.ownedLine))
    }

    func testEveryLineIsCalm() {
        XCTAssertTrue(PromotedPurchase.allLines.contains(PromotedPurchase.close))
        XCTAssertTrue(PromotedPurchase.allLines.contains(PaywallCopy.nowForGood + " " + PaywallCopy.paysTwice))
        for line in PromotedPurchase.allLines { XCTAssertEqual(CopySafety.check(line), [], line) }
    }

    // MARK: The waiting id

    func testTheNewestIntentReplacesOneThatHasNotStarted() {
        let svc = EntitlementService(startListening: false)
        XCTAssertNil(svc.pendingIntentProductID)
        svc.receiveIntent(productID: plus)
        svc.receiveIntent(productID: pack)
        XCTAssertEqual(svc.takeIntent(), pack)
        XCTAssertNil(svc.pendingIntentProductID)
        XCTAssertNil(svc.takeIntent(), "taken once, so bought once")
    }

    func testAnIntentDuringAPurchaseIsKeptForAfterIt() {
        let svc = EntitlementService(startListening: false)
        svc.receiveIntent(productID: plus)
        XCTAssertEqual(svc.takeIntent(), plus)            // its purchase starts
        svc.receiveIntent(productID: pack)
        XCTAssertEqual(svc.pendingIntentProductID, pack)
    }

    // MARK: Buying by id

    private func storeSession() throws -> SKTestSession {
        let session = try SKTestSession(configurationFileNamed: "WordFlora")
        // Session settings persist in the simulator's store between tests, a simulated error included.
        session.resetToDefaultState()
        session.disableDialogs = true
        session.askToBuyEnabled = false
        session.clearTransactions()
        return session
    }

    func testOnlyTheTwoProductsCanBeBoughtById() async throws {
        let session = try storeSession()
        let svc = EntitlementService(startListening: false)
        for id in ["plus_yearly", "plus_monthly", "something_else", ""] {
            let outcome = await svc.purchase(productID: id)
            XCTAssertEqual(outcome, .failed, id)
        }
        XCTAssertTrue(session.allTransactions().isEmpty)
        XCTAssertFalse(svc.isTransacting)
    }

    /// Nothing was loaded before: the purchase loads its own product first.
    func testBuyingByIdLoadsTheProductFirst() async throws {
        let session = try storeSession()
        let svc = EntitlementService(startListening: false)
        XCTAssertNil(svc.lifetimeProduct); XCTAssertTrue(svc.packProducts.isEmpty)
        let first = await svc.purchase(productID: plus)
        XCTAssertEqual(first, .success); XCTAssertTrue(svc.state.hasLifetime)
        let second = await svc.purchase(productID: pack)
        XCTAssertEqual(second, .success); XCTAssertTrue(svc.ownsPack(PackCatalog.frostLanternId))
        XCTAssertEqual(session.allTransactions().count, 2)
        session.clearTransactions()
    }

    func testAProductThatCannotLoadIsNotAFailedPurchase() async throws {
        let session = try storeSession()
        let svc = EntitlementService(startListening: false)
        svc.debugFailStore()
        for id in [plus, pack] {
            let outcome = await svc.purchase(productID: id)
            XCTAssertEqual(outcome, .notLoaded, id)
        }
        XCTAssertTrue(session.allTransactions().isEmpty)
        XCTAssertFalse(svc.isTransacting)
        // The Plus and Seasons pages' own purchases answer as before.
        let page = await svc.purchase(), packPage = await svc.purchasePack(PackCatalog.frostLanternId)
        XCTAssertEqual(page, .failed); XCTAssertEqual(packPage, .failed)
    }

    func testAPurchaseThatWasTriedAndFailedStaysFailed() async throws {
        let session = try storeSession()
        defer { session.resetToDefaultState() }
        let svc = EntitlementService(startListening: false)
        try await session.setSimulatedError(.purchase(.productUnavailable), forAPI: .purchase)
        for id in [plus, pack] {
            let outcome = await svc.purchase(productID: id)
            XCTAssertEqual(outcome, .failed, id)
        }
        XCTAssertNotNil(svc.lifetimeProduct); XCTAssertFalse(svc.packProducts.isEmpty, "both loaded, so both were tried")
    }

    // MARK: No ad because of it, or in the middle of it

    private func makeApp() throws -> AppModel {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "wf-promoted-\(UUID().uuidString)")!)
        settings.ageBand = .eighteenPlus; settings.onboardingComplete = true
        let app = AppModel(container: try SharedContainer.make(inMemory: true), settings: settings,
                           bank: WordBank(schemaVersion: 1, bankVersion: "t", entries: [], daily: DailyConfig(epoch: "2026-01-01", seed: 1)))
        app.ads.offline = true
        return app
    }

    func testNoFullScreenAdWhileAPromotedPurchaseWaitsOrRuns() throws {
        let app = try makeApp()
        XCTAssertFalse(app.adInputs().sheetUp); XCTAssertTrue(app.mayStillShowFullScreenAd)
        app.entitlements.receiveIntent(productID: plus)
        XCTAssertTrue(app.adInputs().sheetUp, "waiting"); XCTAssertFalse(app.mayStillShowFullScreenAd)
        app.promotedPurchaseActive = true
        _ = app.entitlements.takeIntent()
        XCTAssertTrue(app.adInputs().sheetUp, "running"); XCTAssertFalse(app.mayStillShowFullScreenAd)
        XCTAssertTrue(app.mayStillLoadAds, "the quiet banner is not touched")
        app.promotedPurchaseActive = false
        XCTAssertFalse(app.adInputs().sheetUp); XCTAssertTrue(app.mayStillShowFullScreenAd)
    }
}

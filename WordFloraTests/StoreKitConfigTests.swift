import XCTest
import StoreKit
import StoreKitTest
@testable import WordFlora

/// Proves the local StoreKit configuration matches what App Store Connect must contain.
@MainActor
final class StoreKitConfigTests: XCTestCase {
    var session: SKTestSession!

    override func setUp() async throws {
        session = try SKTestSession(configurationFileNamed: "WordFlora")      // bundled copy of Config/WordFlora.storekit
        session.disableDialogs = true
        // Session settings persist in the simulator's store between tests: start every test without Ask to Buy.
        session.askToBuyEnabled = false
        session.billingGracePeriodIsEnabled = false
        session.shouldEnterBillingRetryOnRenewal = false
        session.clearTransactions()
    }

    func testBothPlansLoadWithTheRightPricesAndPeriods() async throws {
        let products = try await Product.products(for: PlusPlan.allProductIDs)
        XCTAssertEqual(Set(products.map(\.id)), PlusPlan.allProductIDs)
        let yearly = try XCTUnwrap(products.first { $0.id == "plus_yearly" })
        let monthly = try XCTUnwrap(products.first { $0.id == "plus_monthly" })
        XCTAssertEqual(yearly.price, Decimal(string: "12.99")); XCTAssertEqual(monthly.price, Decimal(string: "3.99"))
        XCTAssertEqual(yearly.subscription?.subscriptionPeriod.unit, .year)
        XCTAssertEqual(monthly.subscription?.subscriptionPeriod.unit, .month)
        XCTAssertTrue(yearly.isFamilyShareable); XCTAssertTrue(monthly.isFamilyShareable)
    }

    func testYearlyHasAThreeDayFreeTrialAndMonthlyHasNone() async throws {
        let products = try await Product.products(for: PlusPlan.allProductIDs)
        let yearly = try XCTUnwrap(products.first { $0.id == "plus_yearly" })
        let monthly = try XCTUnwrap(products.first { $0.id == "plus_monthly" })
        let offer = try XCTUnwrap(yearly.subscription?.introductoryOffer)
        XCTAssertEqual(offer.paymentMode, .freeTrial)
        XCTAssertEqual(offer.period.unit, .day); XCTAssertEqual(offer.period.value, 3)
        XCTAssertNil(monthly.subscription?.introductoryOffer)
    }

    /// No longer offered, but a subscription someone already has is still Plus.
    func testASubscriptionStillTurnsOnPlus() async throws {
        let svc = EntitlementService(startListening: false)
        XCTAssertFalse(svc.state.hasPlus)
        try await session.buyProduct(identifier: "plus_monthly")
        // StoreKit publishes the new entitlement asynchronously; poll briefly instead of racing it.
        for _ in 0..<20 where !svc.state.hasPlus { try await Task.sleep(nanoseconds: 100_000_000); await svc.refresh() }
        XCTAssertTrue(svc.state.hasPlus); XCTAssertTrue(svc.state.hasRemoveAds); XCTAssertTrue(svc.state.hasCloudSync)
    }

    func testExpiredOrRefundedSubscriptionTurnsPlusOffButKeepsData() async throws {
        let svc = EntitlementService(startListening: false)
        try await session.buyProduct(identifier: "plus_monthly")
        await svc.refresh(); XCTAssertTrue(svc.state.hasPlus)
        try session.expireSubscription(productIdentifier: "plus_monthly")
        // StoreKit applies the expiry asynchronously; poll briefly instead of racing it.
        for _ in 0..<20 where svc.state.hasPlus {
            try await Task.sleep(nanoseconds: 100_000_000)
            await svc.refresh()
        }
        XCTAssertFalse(svc.state.hasPlus)
    }

    /// Runs the delivered path against StoreKit, plain refresh included. Apple's list may already show the purchase
    /// here, so that a delivery counts without the list is proven in PaywallRulesTests, not by this test.
    func testRefreshingWithADeliveredPurchaseHasPlus() async throws {
        let svc = EntitlementService(startListening: false)
        let bought = try await session.buyProduct(identifier: "plus_monthly")
        await svc.refresh(delivered: bought)
        XCTAssertTrue(svc.state.hasPlus)
        await svc.refresh()
        XCTAssertTrue(svc.state.hasPlus)
    }

    /// A renewal the App Store could not charge keeps Plus on through the billing grace period.
    func testAFailedRenewalKeepsPlusOnInGrace() async throws {
        session.billingGracePeriodIsEnabled = true
        session.shouldEnterBillingRetryOnRenewal = true
        let svc = EntitlementService(startListening: false)
        try await session.buyProduct(identifier: "plus_monthly")
        try await waitFor(svc) { $0.hasPlus }
        try session.forceRenewalOfSubscription(productIdentifier: "plus_monthly")
        try await waitFor(svc) { $0.inGracePeriod }
        XCTAssertTrue(svc.state.inGracePeriod); XCTAssertTrue(svc.state.hasPlus)
    }

    /// The app must never say "Welcome" while Plus is still off: purchase() waits for the entitlement to appear.
    func testPurchaseOnlyReportsSuccessOnceTheEntitlementIsLive() async throws {
        let svc = EntitlementService(startListening: false)
        await svc.loadProducts()
        let outcome = await svc.purchase()
        XCTAssertEqual(outcome, .success)
        XCTAssertTrue(svc.state.hasPlus)
    }

    // MARK: WordFlora Plus, paid once (plus_lifetime)

    /// StoreKit publishes entitlement changes asynchronously; poll briefly instead of racing it.
    private func waitFor(_ svc: EntitlementService, _ done: (EntitlementState) -> Bool) async throws {
        for _ in 0..<30 where !done(svc.state) { try await Task.sleep(nanoseconds: 100_000_000); await svc.refresh() }
    }

    func testPlusLoadsAsAFamilySharedNonConsumable() async throws {
        let products = try await Product.products(for: [PlusPlan.lifetimeID])
        let lifetime = try XCTUnwrap(products.first)
        XCTAssertEqual(lifetime.id, "plus_lifetime")
        XCTAssertEqual(lifetime.type, .nonConsumable)
        XCTAssertEqual(lifetime.price, Decimal(string: "7.99"))
        XCTAssertEqual(lifetime.displayName, "WordFlora Plus")
        XCTAssertTrue(lifetime.isFamilyShareable)
        XCTAssertNil(lifetime.subscription)
    }

    // MARK: Frost & Lantern (pack_frost_lantern)

    func testFrostAndLanternLoadsAsAFamilySharedNonConsumable() async throws {
        let svc = EntitlementService(startListening: false)
        await svc.loadPackProducts()
        let pack = try XCTUnwrap(svc.packProducts[PackCatalog.frostLanternId])
        XCTAssertEqual(pack.id, "pack_frost_lantern"); XCTAssertEqual(pack.type, .nonConsumable)
        XCTAssertEqual(pack.price, UITestPrices.packs[PackCatalog.frostLanternId])
        XCTAssertEqual(pack.displayName, "Frost & Lantern"); XCTAssertTrue(pack.isFamilyShareable)
        XCTAssertTrue(svc.packIsLive(PackCatalog.frostLanternId), "offered, so its surfaces show")
    }

    /// Settings opens after a failed load at launch: the pack is asked for again, and its row can show. Once it is
    /// there, opening Settings asks no more.
    func testAPackThatFailedToLoadIsAskedForAgainUntilItIsThere() async throws {
        let svc = EntitlementService(startListening: false)
        svc.debugFailStore()
        let first = await svc.loadPackProductsIfMissing()
        XCTAssertTrue(first, "asked"); XCTAssertFalse(svc.packIsLive(PackCatalog.frostLanternId))
        svc.debugFailStore(false)
        let second = await svc.loadPackProductsIfMissing()
        XCTAssertTrue(second, "asked again"); XCTAssertTrue(svc.packIsLive(PackCatalog.frostLanternId))
        let third = await svc.loadPackProductsIfMissing()
        XCTAssertFalse(third, "already there"); XCTAssertTrue(svc.packIsLive(PackCatalog.frostLanternId))
    }

    func testBuyingThePackOwnsItsPotsAndARefundTakesThemBack() async throws {
        // Listening, as in the app: the refund is delivered, so it also clears a purchase kept until Apple lists it.
        let svc = EntitlementService()
        await svc.loadPackProducts()
        XCTAssertFalse(svc.ownsPack(PackCatalog.frostLanternId))
        let outcome = await svc.purchasePack(PackCatalog.frostLanternId)
        XCTAssertEqual(outcome, .success)
        XCTAssertTrue(svc.ownsPack(PackCatalog.frostLanternId))
        XCTAssertFalse(svc.state.hasPlus, "a pack is not Plus")
        var stats = PotCatalog.Stats(); stats.ownedPacks = svc.state.ownedPacks
        XCTAssertEqual(PotCatalog.state(of: PotCatalog.lanternRed, stats: stats, hasPlus: false), .owned)
        let txn = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == "pack_frost_lantern" })
        try session.refundTransaction(identifier: txn.identifier)
        try await waitFor(svc) { $0.ownedPacks.isEmpty }
        XCTAssertFalse(svc.ownsPack(PackCatalog.frostLanternId))
    }

    /// The UI tests' price preview (`-uitest-prices`) shows exactly the local config's prices.
    func testTheUITestPricePreviewMatchesTheLocalConfig() async throws {
        let plus = try await Product.products(for: [PlusPlan.lifetimeID]).first
        XCTAssertEqual(UITestPrices.plus, plus?.price)
    }

    /// The store answering without the one-time purchase is a failed load (Try again), never an endless wait; the next
    /// good answer clears it.
    func testAMissingProductIsAFailedLoad() async throws {
        let svc = EntitlementService(startListening: false)
        await svc.loadProducts(productID: "not_in_the_store")
        XCTAssertTrue(svc.loadFailed); XCTAssertNil(svc.lifetimeProduct); XCTAssertNil(svc.displayPrice)
        await svc.loadProducts()
        XCTAssertFalse(svc.loadFailed); XCTAssertEqual(svc.displayPrice, "$7.99")
    }

    /// A subscriber who keeps Plus for good: success means the one-time purchase itself is there, and the page then
    /// says the subscription is still running.
    func testASubscriberCanBuyPlusForGood() async throws {
        let svc = EntitlementService(startListening: false)
        try await session.buyProduct(identifier: "plus_monthly")
        try await waitFor(svc) { $0.hasPlus }
        await svc.loadProducts()
        let outcome = await svc.purchase()
        XCTAssertEqual(outcome, .success)
        XCTAssertTrue(svc.state.hasLifetime); XCTAssertTrue(svc.state.paysTwice)
    }

    func testBuyingPlusTurnsItOn() async throws {
        let svc = EntitlementService(startListening: false)
        await svc.loadProducts()
        XCTAssertNotNil(svc.lifetimeProduct)
        XCTAssertFalse(svc.state.hasPlus)
        let outcome = await svc.purchase()
        XCTAssertEqual(outcome, .success)
        XCTAssertTrue(svc.state.hasPlus); XCTAssertTrue(svc.state.hasLifetime)
        XCTAssertTrue(svc.state.hasRemoveAds); XCTAssertTrue(svc.state.hasCloudSync)
        XCTAssertFalse(svc.state.paysTwice)
    }

    func testPlusSurvivesRestore() async throws {
        try await session.buyProduct(identifier: PlusPlan.lifetimeID)
        // A fresh service (a new launch, another device) finds it, and so does Restore purchases.
        let svc = EntitlementService(startListening: false)
        await svc.restore()
        try await waitFor(svc) { $0.hasLifetime }
        XCTAssertTrue(svc.state.hasLifetime); XCTAssertTrue(svc.state.hasPlus)
    }

    func testPlusOutlastsAnExpiredSubscription() async throws {
        let svc = EntitlementService(startListening: false)
        try await session.buyProduct(identifier: "plus_monthly")
        try await session.buyProduct(identifier: PlusPlan.lifetimeID)
        try await waitFor(svc) { $0.paysTwice }
        XCTAssertTrue(svc.state.paysTwice, "lifetime plus a live subscription: the page asks them to cancel it")
        try session.expireSubscription(productIdentifier: "plus_monthly")
        try await waitFor(svc) { !$0.hasActiveSubscription }
        XCTAssertFalse(svc.state.hasActiveSubscription)
        XCTAssertTrue(svc.state.hasPlus); XCTAssertTrue(svc.state.hasLifetime); XCTAssertFalse(svc.state.paysTwice)
    }

    /// Ask to Buy: the purchase waits for a parent, then the approval turns Plus on.
    func testAskToBuyPlusIsPendingUntilApproved() async throws {
        session.askToBuyEnabled = true
        let svc = EntitlementService(startListening: false)
        await svc.loadProducts()
        let outcome = await svc.purchase()
        XCTAssertEqual(outcome, .awaitingApproval, "Ask to Buy: sent to a grown-up")
        XCTAssertFalse(svc.state.hasPlus)
        let waiting = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == PlusPlan.lifetimeID })
        try session.approveAskToBuyTransaction(identifier: waiting.identifier)
        try await waitFor(svc) { $0.hasLifetime }
        XCTAssertTrue(svc.state.hasLifetime); XCTAssertTrue(svc.state.hasPlus)
    }

    func testARefundedPlusTurnsOff() async throws {
        let svc = EntitlementService(startListening: false)
        try await session.buyProduct(identifier: PlusPlan.lifetimeID)
        try await waitFor(svc) { $0.hasLifetime }
        XCTAssertTrue(svc.state.hasLifetime)
        let bought = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == PlusPlan.lifetimeID })
        try session.refundTransaction(identifier: bought.identifier)
        try await waitFor(svc) { !$0.hasPlus }
        XCTAssertFalse(svc.state.hasPlus)
    }
}

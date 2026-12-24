import Foundation
import StoreKit

/// StoreKit 2 wrapper for WordFlora Plus. Verifies transactions, listens for renewals/refunds/Ask to Buy approvals,
/// and exposes a plain `EntitlementState` the rest of the app reads.
@Observable
@MainActor
final class EntitlementService {
    /// `awaitingApproval`: StoreKit's `.pending` (Ask to Buy, a grown-up must approve, maybe hours later).
    /// `pending`: the purchase went through but the entitlement had not shown up yet when we stopped waiting.
    /// `notLoaded`: a promoted purchase whose product the store never gave, so nothing was tried (`purchase(productID:)` only).
    enum PurchaseOutcome: Equatable { case success, pending, awaitingApproval, cancelled, failed, notLoaded }

    /// What a StoreKit purchase result means for the page (the slow-entitlement wait is `pending`, decided after).
    nonisolated static func outcome(storeKitPending: Bool) -> PurchaseOutcome { storeKitPending ? .awaitingApproval : .pending }

    private(set) var state = EntitlementState()
    /// WordFlora Plus, paid once: the only Plus product the app sells, so the only one it loads. A subscriber's status
    /// comes from their transactions and needs no product.
    private(set) var lifetimeProduct: Product?
    private(set) var loadFailed = false
    /// False until the first look at the player's transactions has finished. Ads and sync decisions wait for it.
    private(set) var hasLoaded = false
    private var transactionsInFlight = 0
    /// True while a purchase or a restore is running.
    var isTransacting: Bool { transactionsInFlight > 0 }
    @ObservationIgnored nonisolated(unsafe) private var listener: Task<Void, Never>?
    @ObservationIgnored nonisolated(unsafe) private var intentListener: Task<Void, Never>?

    init(startListening: Bool = true) {
        guard startListening else { hasLoaded = true; return }
        listener = Task { [weak self] in
            for await update in Transaction.updates {
                guard case .verified(let t) = update else { continue }
                await t.finish()
                await self?.refresh(delivered: t)
            }
        }
        intentListener = Task { [weak self] in
            for await intent in PurchaseIntent.intents { self?.receiveIntent(productID: intent.product.id) }
        }
        Task { [weak self] in await self?.refresh(); await self?.loadPackProducts() }
    }

    deinit { listener?.cancel(); intentListener?.cancel() }

    // MARK: Promoted purchases (started on the App Store page)

    /// The product of a promoted purchase that has not started yet. In memory only: closing the app forgets it.
    private(set) var pendingIntentProductID: String?

    /// The newest one replaces one that has not started.
    func receiveIntent(productID: String) { pendingIntentProductID = productID }

    /// Hands over the waiting product and clears it, so one intent is acted on once. One that arrives after this waits
    /// for its own turn.
    @discardableResult
    func takeIntent() -> String? {
        defer { pendingIntentProductID = nil }
        return pendingIntentProductID
    }

    /// Buys a promoted product with the same functions as the Plus and Seasons pages, loading it first if needed. Any
    /// other id is refused. The caller asks the grown-up question first (`PromotedPurchase.step`).
    func purchase(productID: String) async -> PurchaseOutcome {
        guard PromotedPurchase.productIDs.contains(productID) else { return .failed }
        transactionsInFlight += 1; defer { transactionsInFlight -= 1 }
        if let pack = PackCatalog.pack(productID: productID) {
            if packProducts[pack.id] == nil { await loadPackProducts() }
            return packProducts[pack.id] == nil ? .notLoaded : await purchasePack(pack.id)
        }
        if lifetimeProduct == nil { await loadProducts() }
        return lifetimeProduct == nil ? .notLoaded : await purchase()
    }

    /// UI tests only (`-uitest-store-slow`): the store takes this long to answer, so the loading state can be seen.
    private(set) var debugLoadDelay: UInt64 = 0
    func debugSlowStore(seconds: UInt64) { debugLoadDelay = seconds }
    /// UI tests only (`-uitest-store-fail`): the store answers with an error, for the failed state.
    private(set) var debugFailLoad = false
    func debugFailStore(_ fails: Bool = true) { debugFailLoad = fails }

    /// `productID` is only ever another one in tests.
    func loadProducts(productID: String = PlusPlan.lifetimeID) async {
        if debugLoadDelay > 0 { try? await Task.sleep(nanoseconds: debugLoadDelay * 1_000_000_000) }
        if debugFailLoad { try? await Task.sleep(nanoseconds: 800_000_000); loadFailed = true; return }
        do {
            lifetimeProduct = try await Product.products(for: [productID]).first
            // An answer without it counts as failed: the page would otherwise wait on it for ever.
            loadFailed = lifetimeProduct == nil
        } catch {
            loadFailed = true
        }
    }

    /// Verified deliveries Apple's list does not show yet, one per product. In memory only.
    @ObservationIgnored private var kept: [EntitlementState.Delivery] = []
    /// Refreshes can overlap: each reading of the list has a number, and one that began before the last one used is
    /// not used itself.
    @ObservationIgnored private var lastReading = 0
    @ObservationIgnored private var lastUsedReading = 0

    /// Reads Apple's list of current transactions, plus any `delivered` one (a purchase, renewal or refund) the list does
    /// not show yet. Pass only a verified transaction.
    func refresh(delivered: Transaction? = nil) async {
        // A plan that was upgraded to another one no longer counts, even before its own end date.
        if let t = delivered, !t.isUpgraded {
            let new = await Self.delivery(of: t)
            kept = EntitlementState.keeping(new, in: kept)
        }
        lastReading += 1
        let reading = lastReading
        // Non-consumables (the one-time Plus, bought or family-shared) arrive here too, so restore needs nothing extra.
        var listed = [EntitlementState.Delivery]()
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result else { continue }
            listed.append(await Self.delivery(of: t))
        }
        // No await from here on, so a delivery that arrived during the reading is counted.
        guard reading > lastUsedReading else { return }
        lastUsedReading = reading
        let settled = EntitlementState.settling(kept, listed: listed)
        kept = settled.kept
        state = EntitlementState(entries: settled.entries, now: .now)
        hasLoaded = true
    }

    private static func delivery(of t: Transaction) async -> EntitlementState.Delivery {
        .init(record: record(of: t), entry: await entry(for: t))
    }

    private static func record(of t: Transaction) -> EntitlementState.Record {
        .init(id: t.id, productID: t.productID, purchasedAt: t.purchaseDate, revoked: t.revocationDate != nil)
    }

    private static func entry(for t: Transaction) async -> EntitlementState.Entry {
        var entry = EntitlementState.Entry(productID: t.productID, revoked: t.revocationDate != nil, expiresAt: t.expirationDate)
        // Renewal info tells a subscription that will renew from one whose auto-renew is already off, and how long Plus
        // stays on while the App Store retries a failed payment.
        if t.productType == .autoRenewable, let status = await t.subscriptionStatus,
           case .verified(let info) = status.renewalInfo {
            entry.willAutoRenew = info.willAutoRenew
            entry.graceEndsAt = info.gracePeriodExpirationDate
        }
        return entry
    }

    /// UI tests only (`-uitest-prices`): the local StoreKit file's price, shown in place of whatever the simulator's
    /// store answers (some reach the App Store sandbox, some nothing), so the page looks the same on any of them.
    private(set) var previewPrice: Decimal?
    func debugPreviewPrice(_ p: Decimal) { previewPrice = p }

    /// The price of Plus in the store's own currency; nil until the store (or the UI test preview) offers it.
    var displayPrice: String? { previewPrice?.formatted(.currency(code: "USD")) ?? lifetimeProduct?.displayPrice }

    /// Buys Plus once. A subscriber already has Plus, so success waits for the purchase itself, not for Plus.
    func purchase() async -> PurchaseOutcome {
        transactionsInFlight += 1; defer { transactionsInFlight -= 1 }
        guard let product = lifetimeProduct else { return .failed }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                guard case .verified(let t) = verification else { return .failed }
                await t.finish()
                await refresh(delivered: t)
                // Never report success before it shows: StoreKit can take a moment to publish the entitlement.
                for _ in 0..<10 where !state.hasLifetime { try? await Task.sleep(nanoseconds: 200_000_000); await refresh() }
                return state.hasLifetime ? .success : .pending
            case .pending: return Self.outcome(storeKitPending: true)   // Ask to Buy: the listener finishes it when approved
            case .userCancelled: return .cancelled
            @unknown default: return .failed
            }
        } catch { return .failed }
    }

    /// False when the App Store could not be reached (offline, cancelled sign-in, an error); what was found is read
    /// either way.
    @discardableResult
    func restore() async -> Bool {
        transactionsInFlight += 1; defer { transactionsInFlight -= 1 }
        var reached = true
        do { try await AppStore.sync() } catch { reached = false }
        await refresh()
        return reached
    }

    // MARK: Seasonal packs (non-consumables; ownership is read from the transactions above every time)

    /// The packs the store offers, by pack id. Empty until `loadPackProducts` answers (or when the store has none:
    /// the dormant framework shows nothing).
    private(set) var packProducts: [String: Product] = [:]
    /// UI tests only (`-uitest-prices`): the local file's pack prices, so the Seasons surfaces can be checked.
    private(set) var previewPackPrices: [String: Decimal]?
    func debugPreviewPackPrices(_ p: [String: Decimal]) { previewPackPrices = p }

    func loadPackProducts() async {
        if debugFailLoad { return }
        guard let found = try? await Product.products(for: PackCatalog.productIDs) else { return }
        var map = [String: Product]()
        for p in found { if let pack = PackCatalog.pack(productID: p.id) { map[pack.id] = p } }
        packProducts = map
    }

    /// Asks again after a failed load, so the packs' surfaces can still appear in this session. Quiet either way: no
    /// product, no surface. True when the store was asked.
    @discardableResult
    func loadPackProductsIfMissing() async -> Bool {
        guard packProducts.isEmpty else { return false }
        await loadPackProducts()
        return true
    }

    func offersPack(_ id: String) -> Bool { packDisplayPrice(id) != nil }
    func ownsPack(_ id: String) -> Bool { state.ownedPacks.contains(id) }
    /// A pack's surfaces show while the store offers it or the player owns it.
    func packIsLive(_ id: String) -> Bool {
        guard let pack = PackCatalog.pack(id: id) else { return false }
        return PackCatalog.isLive(pack, offered: offersPack(id), owned: ownsPack(id))
    }

    func packDisplayPrice(_ id: String) -> String? {
        if let p = packProducts[id] { return p.displayPrice }
        return previewPackPrices?[id].map { $0.formatted(.currency(code: "USD")) }
    }

    func purchasePack(_ id: String) async -> PurchaseOutcome {
        transactionsInFlight += 1; defer { transactionsInFlight -= 1 }
        guard let product = packProducts[id] else { return .failed }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                guard case .verified(let t) = verification else { return .failed }
                await t.finish()
                await refresh(delivered: t)
                for _ in 0..<10 where !ownsPack(id) { try? await Task.sleep(nanoseconds: 200_000_000); await refresh() }
                return ownsPack(id) ? .success : .pending
            case .pending: return Self.outcome(storeKitPending: true)
            case .userCancelled: return .cancelled
            @unknown default: return .failed
            }
        } catch { return .failed }
    }

    /// Test and preview hook: pretend a subscription is active.
    func debugForce(_ s: EntitlementState) { state = s; hasLoaded = true }
    func debugSetLoaded(_ v: Bool) { hasLoaded = v }
}

import Foundation

/// WordFlora Plus: one subscription group, two plans, both unlock "no ads" and iCloud sync (spec section 13).
enum PlusPlan: CaseIterable {
    case yearly, monthly

    static let groupName = "WordFlora Plus"
    var productID: String { self == .yearly ? "plus_yearly" : "plus_monthly" }
    static var allProductIDs: Set<String> { Set(allCases.map(\.productID)) }

    /// Plus Forever: one non-consumable, Family Sharing on. Kept apart from the subscription plans so the trial and
    /// renewal copy never touches it.
    static let lifetimeID = "plus_lifetime"
    static let lifetimeName = "Plus Forever"
    /// Every product that turns Plus on.
    static var plusProductIDs: Set<String> { allProductIDs.union([lifetimeID]) }
}

/// What the Plus page offers: the two subscription plans and Plus Forever. Yearly is the default choice.
enum PlusChoice: Hashable, CaseIterable {
    case yearly, monthly, lifetime

    var plan: PlusPlan? {
        switch self { case .yearly: .yearly; case .monthly: .monthly; case .lifetime: nil }
    }
    var productID: String { plan?.productID ?? PlusPlan.lifetimeID }
}

struct EntitlementState: Equatable {
    var activeProductIDs: Set<String> = []
    var hasPlus: Bool { !activeProductIDs.isDisjoint(with: PlusPlan.plusProductIDs) }
    var hasRemoveAds: Bool { hasPlus }
    var hasCloudSync: Bool { hasPlus }
    /// Plus Forever owned (bought or family-shared, not refunded). It wins over any subscription state.
    var hasLifetime: Bool { activeProductIDs.contains(PlusPlan.lifetimeID) }
    var hasActiveSubscription: Bool { !activeProductIDs.isDisjoint(with: PlusPlan.allProductIDs) }
    /// The live subscription plan (yearly wins if both somehow exist); nil for Plus Forever alone or no Plus.
    var activePlan: PlusPlan? { PlusPlan.allCases.first { activeProductIDs.contains($0.productID) } }
    /// Seasonal packs owned now (bought or family-shared, not refunded). Plus never includes them.
    var ownedPacks: Set<String> { PackCatalog.owned(activeProductIDs: activeProductIDs) }
    /// False once every live subscription has auto-renew turned off (StoreKit's renewal info). Unknown counts as on.
    var subscriptionRenews = true
    /// When the live subscription stops counting: the end of its paid period, or of its grace period (the latest one,
    /// if there are two).
    var subscriptionEndsAt: Date?
    /// The App Store could not charge the renewal and is trying again; Plus stays on meanwhile. False when another live
    /// subscription is paid.
    var inGracePeriod = false
    /// Someone who owns Plus Forever and still has a subscription that will renew is paying twice; the page says so.
    /// With auto-renew already off nothing more is charged, so the page only says when the subscription ends.
    var paysTwice: Bool { hasLifetime && hasActiveSubscription && subscriptionRenews }
    /// Plus Forever beside a subscription that will not renew: the day it ends, for one calm line (nil otherwise).
    var subscriptionEndsBesideLifetime: Date? {
        hasLifetime && hasActiveSubscription && !subscriptionRenews ? subscriptionEndsAt : nil
    }

    init(activeProductIDs: Set<String> = [], subscriptionRenews: Bool = true, subscriptionEndsAt: Date? = nil) {
        self.activeProductIDs = activeProductIDs
        self.subscriptionRenews = subscriptionRenews
        self.subscriptionEndsAt = subscriptionEndsAt
    }

    /// One transaction as the entitlement rules see it (StoreKit's `Transaction`, reduced to what matters).
    struct Entry: Equatable {
        var productID: String
        var revoked = false
        var expiresAt: Date?
        /// The end of the billing grace period, when a renewal could not be charged.
        var graceEndsAt: Date? = nil
        /// A subscription's renewal info `willAutoRenew`; nil when unknown (and for non-consumables).
        var willAutoRenew: Bool? = nil

        /// When a subscription stops counting: its paid period, or the grace period after it.
        var countsUntil: Date? { expiresAt.map { max($0, graceEndsAt ?? $0) } }
    }

    /// The listed entries with a just-delivered one in place of any for the same product.
    static func merging(_ entries: [Entry], delivered: Entry?) -> [Entry] {
        guard let delivered else { return entries }
        return entries.filter { $0.productID != delivered.productID } + [delivered]
    }

    /// What tells one transaction from another when a delivered one meets Apple's list.
    struct Record: Equatable {
        var id: UInt64
        var productID: String
        var purchasedAt: Date
        var revoked = false
    }

    /// Whether a delivered transaction may replace what is listed for its product. An older one never does, and a refund
    /// only does when it is of the listed transaction itself: a late notice about an old renewal must not turn Plus off
    /// for someone still paying. With nothing listed, it always counts.
    static func deliveryCounts(_ delivered: Record, listed: [Record]) -> Bool {
        listed.filter { $0.productID == delivered.productID }.allSatisfy {
            delivered.revoked ? $0.id == delivered.id : $0.purchasedAt <= delivered.purchasedAt
        }
    }

    /// One transaction, listed or delivered: which one it is, and what it gives.
    struct Delivery: Equatable {
        var record: Record
        var entry: Entry
    }

    /// The kept deliveries, one per product, with a new one added. It meets the kept one by the same rules as Apple's
    /// list: an older one never replaces a newer one, and a refund replaces only the transaction it is of.
    static func keeping(_ new: Delivery, in kept: [Delivery]) -> [Delivery] {
        guard deliveryCounts(new.record, listed: kept.map(\.record)) else { return kept }
        return kept.filter { $0.record.productID != new.record.productID } + [new]
    }

    /// What counts now, and which deliveries still wait for Apple's list to catch up. One is dropped once the list shows
    /// that transaction or a newer one, so the list is the authority again. A refund waits until the list shows the
    /// refund too (or something newer): a list that still has the purchase must not turn Plus back on.
    static func settling(_ kept: [Delivery], listed: [Delivery]) -> (entries: [Entry], kept: [Delivery]) {
        let records = listed.map(\.record)
        let waiting = kept.filter { k in
            !records.contains { l in
                if l.id == k.record.id { return l.revoked || !k.record.revoked }
                // Only one plan of the group runs at a time, so a newer plan also takes the place of a kept one.
                let replaces = l.productID == k.record.productID
                    || PlusPlan.allProductIDs.isSuperset(of: [l.productID, k.record.productID])
                return replaces && l.purchasedAt > k.record.purchasedAt
            }
        }
        let entries = waiting.filter { deliveryCounts($0.record, listed: records) }
            .reduce(listed.map(\.entry)) { merging($0, delivered: $1.entry) }
        return (entries, waiting)
    }

    /// Plus from the player's current transactions: refunded or revoked ones never count, a subscription counts until
    /// its paid period and any grace period are over, and Plus Forever never expires.
    init(entries: [Entry], now: Date) {
        var ids = Set<String>()
        var renews = false, anySub = false, anyPaid = false
        var ends: Date?
        for e in entries where !e.revoked {
            if e.productID != PlusPlan.lifetimeID, let end = e.countsUntil, end <= now { continue }
            ids.insert(e.productID)
            if PlusPlan.allProductIDs.contains(e.productID) {
                anySub = true
                if e.willAutoRenew != false { renews = true }
                if e.expiresAt.map({ $0 > now }) ?? true { anyPaid = true }
                if let end = e.countsUntil { ends = max(ends ?? end, end) }
            }
        }
        self.activeProductIDs = ids
        self.subscriptionRenews = anySub ? renews : true
        self.subscriptionEndsAt = ends
        self.inGracePeriod = anySub && !anyPaid
    }
}

enum PaywallMath {
    static func savingsPercent(yearly: Double, monthly: Double) -> Int {
        guard yearly > 0, monthly > 0 else { return 0 }
        return Int(((1 - yearly / (monthly * 12)) * 100).rounded())
    }
    static func perMonth(yearly: Double) -> Double { (yearly / 12 * 100).rounded() / 100 }
}

/// Plain, honest subscription copy: price, renewal and how to cancel are always stated; trial wording only
/// for eligible people (spec sections 13, 18). No countdowns or pressure.
enum PaywallCopy {
    struct Copy: Equatable { var headline: String; var detail: String; var cta: String; var finePrint: String }

    static let benefits = ["No ads, ever", "Sync your garden with iCloud", "Share it with your family"]
    /// On a Mac there are no ads, so "No ads, ever" is not offered as a benefit.
    static func benefits(isMac: Bool) -> [String] { isMac ? benefits.filter { $0 != "No ads, ever" } : benefits }

    static func make(plan: PlusPlan, displayPrice: String, trialEligible: Bool) -> Copy {
        // Apple's 24-hour rule and where to cancel, as the store listing says it (not the app's own Settings).
        let renew = renewal
        switch plan {
        case .yearly:
            let trial = trialEligible
            return Copy(headline: "Yearly", detail: "Best value",
                        cta: trial ? trialCTA : "Subscribe",
                        finePrint: trial ? "3 days free, then \(displayPrice) per year. \(renew)" : "\(displayPrice) per year. \(renew)")
        case .monthly:
            return Copy(headline: "Monthly", detail: "Flexible", cta: "Subscribe", finePrint: "\(displayPrice) per month. \(renew)")
        }
    }

    static let renewal = "Renews automatically unless cancelled at least 24 hours before the end of the period. Cancel anytime in your App Store account settings."
    /// A non-breaking hyphen, so "3-day" never splits at the largest text sizes.
    static let trialCTA = "Start 3\u{2011}day free trial"

    /// A plan's price in words on its card ("$12.99 a year", "$3.99 a month", "$34.99 once"), never "/yr".
    static func priceLine(_ price: String, choice: PlusChoice) -> String {
        switch choice {
        case .yearly: return "\(price) a year"
        case .monthly: return "\(price) a month"
        case .lifetime: return "\(price) once"
        }
    }

    // The page's other lines (all checked by CopySafety through `all`).
    static let loadFailed = "We couldn't load the plans. Check your connection and try again."
    static let tryAgain = "Try again"
    static let loadingPrices = "Loading prices"
    static let ownedSubscription = "You have WordFlora Plus"

    /// The moment Plus turns on, on the Plus page (said to VoiceOver too).
    static func justOn(adsWereOn: Bool, syncNeedsRestart: Bool) -> String {
        var s = "Plus is on."
        if adsWereOn { s += " Ads are off." }
        s += syncNeedsRestart ? " iCloud sync starts next time you open WordFlora." : " Your garden syncs with iCloud."
        return s
    }

    /// The active card's plan line: "Yearly plan · renews Nov 7, 2027", or the end date when auto-renew is off.
    static func planLine(plan: PlusPlan, renews: Bool, endsAt: Date?) -> String {
        let name = plan == .yearly ? "Yearly plan" : "Monthly plan"
        guard let endsAt else { return name }
        let day = endsAt.formatted(date: .abbreviated, time: .omitted)
        return renews ? "\(name) · renews \(day)" : "\(name) · ends \(day). Auto-renew is off."
    }

    /// A renewal the App Store could not charge, during the grace period.
    static let graceLine = "The App Store couldn't renew your plan. Check your payment details. Plus is still on."

    /// The active card's line under its title. Never a date that has passed: the grace line in the grace period, and the
    /// plan's name alone when its date went by with the app still open.
    static func activeLine(_ state: EntitlementState, now: Date) -> String {
        if state.hasLifetime { return ownedLifetimeDetail }
        if state.inGracePeriod { return graceLine }
        return planLine(plan: state.activePlan ?? .yearly, renews: state.subscriptionRenews,
                        endsAt: state.subscriptionEndsAt.flatMap { $0 > now ? $0 : nil })
    }

    /// The Settings row's short plan name beside "WordFlora Plus is on". Plus Forever wins.
    static func planShort(_ state: EntitlementState) -> String? {
        if state.hasLifetime { return "Forever" }
        switch state.activePlan { case .yearly: return "Yearly"; case .monthly: return "Monthly"; case nil: return nil }
    }
    static let restore = "Restore purchases"
    /// The purchase went through but Plus had not shown up yet.
    static let pendingSlow = "Almost there. If Plus is not on in a moment, tap Restore purchases in Settings."
    /// Ask to Buy (StoreKit pending): a grown-up must approve, maybe hours later.
    static let awaitingApproval = "Sent to a grown-up to approve. Plus turns on once it's approved."
    static let failed = "We couldn't confirm that purchase. If you see a charge, tap Restore purchases in Settings."
    /// After the app's one Restore purchases (WordFlora Settings, Plus section): it brings back Plus, Plus Forever and
    /// any season pack, so one line covers them all. Never gated: it never charges.
    static let restoredOn = "Your purchases are back."
    static let restoredNone = "No purchases found for this Apple ID."
    /// Restore could not reach the App Store (offline, a cancelled sign-in): never "No purchases found" then.
    static let restoreFailed = "Couldn't reach the App Store. Try again."

    /// The one line after Restore purchases.
    static func restoreLine(reached: Bool, found: Bool) -> String {
        found ? restoredOn : (reached ? restoredNone : restoreFailed)
    }

    /// Plus Forever's one honest line, on its row and under the button.
    static let lifetimeLine = "Pay once, keep Plus on this Apple ID. No renewals."

    static func lifetime(displayPrice: String) -> Copy {
        Copy(headline: PlusPlan.lifetimeName, detail: "Pay once", cta: "Buy \(PlusPlan.lifetimeName)",
             finePrint: displayPrice.isEmpty ? lifetimeLine : "One payment of \(displayPrice). \(lifetimeLine)")
    }

    static func make(choice: PlusChoice, displayPrice: String, trialEligible: Bool) -> Copy {
        guard let plan = choice.plan else { return lifetime(displayPrice: displayPrice) }
        return make(plan: plan, displayPrice: displayPrice, trialEligible: trialEligible)
    }

    static let redeem = "Redeem a code"
    static let ownedLifetime = "You have Plus Forever"
    static let ownedLifetimeDetail = "Paid once. No renewals."
    static let paysTwice = "You still have a subscription. Cancel it so you aren't charged twice."
    /// Plus Forever beside a subscription whose auto-renew is already off: nothing more to do, just the end date.
    static func subscriptionEnds(on date: String) -> String {
        "Your subscription ends on \(date) and will not renew. Plus Forever keeps going after that."
    }
    static let cancelSubscription = "Cancel the subscription"

    /// Every Plus page line outside the plan copy, for the copy checks.
    static var all: [String] {
        [lifetimeLine, lifetime(displayPrice: "$34.99").finePrint, lifetime(displayPrice: "").cta, redeem,
         ownedLifetime, ownedLifetimeDetail, paysTwice, subscriptionEnds(on: "December 1, 2026"), cancelSubscription,
         renewal, trialCTA, priceLine("$12.99", choice: .yearly), priceLine("$3.99", choice: .monthly),
         priceLine("$34.99", choice: .lifetime), loadFailed, tryAgain, loadingPrices, ownedSubscription, graceLine,
         restore, pendingSlow, awaitingApproval, failed, restoredOn, restoredNone, restoreFailed, PlusEntry.isOn, PlusEntry.purchasesTitle, "Yearly", "Monthly", "Forever",
         justOn(adsWereOn: true, syncNeedsRestart: true), justOn(adsWereOn: true, syncNeedsRestart: false),
         justOn(adsWereOn: false, syncNeedsRestart: true), justOn(adsWereOn: false, syncNeedsRestart: false),
         planLine(plan: .yearly, renews: true, endsAt: Date(timeIntervalSince1970: 1_826_000_000)),
         planLine(plan: .monthly, renews: false, endsAt: Date(timeIntervalSince1970: 1_826_000_000)), planLine(plan: .yearly, renews: true, endsAt: nil)]
    }
}

/// A grown-up check before any purchase or outbound link (web page, mail, subscription management) for young
/// players and unknown ages (spec sections 11, 13).
enum ParentalGate {
    struct Challenge: Equatable { var question: String; var answer: Int }

    enum Copy {
        static let title = "For grown-ups"
        static let prompt = "Please ask a grown-up to answer this before continuing."
        static let wrong = "Not quite. Try again."
    }

    /// What tapping a link that leaves the app does: open it straight away, or ask a grown-up first.
    enum Outbound: Equatable { case open(URL), askFirst(URL) }

    static func outbound(_ url: URL, ageBand: AgeBand?) -> Outbound {
        isRequired(ageBand: ageBand) ? .askFirst(url) : .open(url)
    }

    static func challenge(seed: UInt64) -> Challenge {
        var rng = SplitMix64(seed: seed)
        let a = 13 + Int(rng.next() % 7)      // 13...19
        let b = 8 + Int(rng.next() % 2)       // 8...9
        return Challenge(question: "What is \(a) × \(b)?", answer: a * b)
    }

    static func check(answer: String, against c: Challenge) -> Bool {
        Int(answer.trimmingCharacters(in: .whitespaces)) == c.answer
    }

    static func isRequired(ageBand: AgeBand?) -> Bool { ageBand == nil || ageBand == .under13 }
}

/// The Settings way into Plus, in the "Purchases" section for every age. Young players and unknown ages see the row as
/// "WordFlora Plus" (no ad or price pitch), and Plus opens with one calm line saying the game is complete without it. Teen and adult players see the usual row. The purchase itself still
/// asks a grown-up first (ParentalGate); nothing changes on the play screens.
enum PlusEntry {
    static let grownUps = "For grown-ups"
    static let introLine = "WordFlora is complete without Plus. Plus removes ads for grown-up players and syncs the garden with iCloud."
    /// On a Mac there are no ads to remove, so the copy says only what Plus does there.
    static let introLineMac = "WordFlora is complete without Plus. Plus syncs the garden with iCloud."

    /// Once Plus is on, every age sees the same row: it says so (the owner could not tell after buying).
    static let isOn = "WordFlora Plus is on"

    /// Settings groups everything bought under one header, for every age (owner, 2026-11-07): the Plus row, Seasons,
    /// Restore purchases and, for a live subscription, Manage subscription. The rows keep their own grown-up gates.
    static let purchasesTitle = "Purchases"

    static func rowTitle(ageBand: AgeBand?, hasPlus: Bool = false, isMac: Bool = AppPlatform.isMac) -> String {
        if hasPlus { return isOn }
        if ParentalGate.isRequired(ageBand: ageBand) { return PlusPlan.groupName }
        return isMac ? "Sync your garden with iCloud" : "Remove ads and sync with iCloud"
    }
    static func intro(ageBand: AgeBand?, isMac: Bool = AppPlatform.isMac) -> String? {
        ParentalGate.isRequired(ageBand: ageBand) ? (isMac ? introLineMac : introLine) : nil
    }
}

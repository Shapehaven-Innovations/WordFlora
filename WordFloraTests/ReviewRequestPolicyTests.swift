import XCTest
@testable import WordFlora

final class ReviewRequestPolicyTests: XCTestCase {
    private let day: TimeInterval = 86_400
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func freshDefaults() -> UserDefaults {
        UserDefaults(suiteName: "ReviewRequestPolicyTests.\(UUID().uuidString)")!
    }

    /// A policy past the launch threshold unless told otherwise.
    private func policy(_ defaults: UserDefaults, version: String = "1.0", launches: Int = ReviewRequestPolicy.launchesNeeded) -> ReviewRequestPolicy {
        let policy = ReviewRequestPolicy(defaults: defaults, appVersion: version)
        for _ in 0..<launches { policy.noteLaunch() }
        return policy
    }

    func testNoAskBeforeTheThirdForegroundLaunch() {
        let defaults = freshDefaults()
        let p = policy(defaults, launches: 0)
        XCTAssertFalse(p.consumeRequest(isQuiet: true, now: start))
        for _ in 1..<ReviewRequestPolicy.launchesNeeded {
            p.noteLaunch()
            XCTAssertFalse(p.consumeRequest(isQuiet: true, now: start))
        }
        XCTAssertNil(defaults.object(forKey: ReviewRequestPolicy.Key.lastAskedDate))
        p.noteLaunch()
        XCTAssertTrue(p.consumeRequest(isQuiet: true, now: start))
    }

    func testNotQuietRecordsNothingAndTheSameMomentAsksOnceQuiet() {
        let defaults = freshDefaults()
        let p = policy(defaults)
        XCTAssertTrue(p.isDue(now: start))
        XCTAssertFalse(p.consumeRequest(isQuiet: false, now: start))
        XCTAssertNil(defaults.object(forKey: ReviewRequestPolicy.Key.lastAskedDate))
        XCTAssertNil(defaults.string(forKey: ReviewRequestPolicy.Key.lastAskedVersion))
        XCTAssertTrue(p.consumeRequest(isQuiet: true, now: start))
        XCTAssertFalse(p.isDue(now: start))
    }

    func testIsDueRecordsNothing() {
        let defaults = freshDefaults()
        let p = policy(defaults)
        XCTAssertTrue(p.isDue(now: start))
        XCTAssertTrue(p.isDue(now: start))
        XCTAssertNil(defaults.object(forKey: ReviewRequestPolicy.Key.lastAskedDate))
    }

    func testQuietNeedsAnActiveSceneAndEveryActivityFlagOff() {
        func quiet(round: Bool = false, purchase: Bool = false, ad: Bool = false, scene: Bool = true) -> Bool {
            ReviewRequestPolicy.isQuiet(roundInProgress: round, purchaseInProgress: purchase, adBusy: ad, sceneActive: scene)
        }
        XCTAssertTrue(quiet())
        XCTAssertFalse(quiet(round: true))
        XCTAssertFalse(quiet(purchase: true))
        XCTAssertFalse(quiet(ad: true))
        XCTAssertFalse(quiet(scene: false))
    }

    func testALastAskDatedInTheFutureDoesNotAsk() {
        let defaults = freshDefaults()
        XCTAssertTrue(policy(defaults, version: "1.0").consumeRequest(isQuiet: true, now: start))
        let next = ReviewRequestPolicy(defaults: defaults, appVersion: "1.1")
        XCTAssertFalse(next.consumeRequest(isQuiet: true, now: start - 30 * day))
        XCTAssertEqual(defaults.object(forKey: ReviewRequestPolicy.Key.lastAskedDate) as? Date, start)
    }

    func testANewVersionWithFewerThanThreeLaunchesDoesNotAsk() {
        let defaults = freshDefaults()
        let p = policy(defaults, version: "2.0", launches: ReviewRequestPolicy.launchesNeeded - 1)
        XCTAssertFalse(p.consumeRequest(isQuiet: true, now: start))
        p.noteLaunch()
        XCTAssertTrue(p.consumeRequest(isQuiet: true, now: start))
    }

    func testAsksOncePerVersionEvenAfter120Days() {
        let defaults = freshDefaults()
        let p = policy(defaults)
        XCTAssertTrue(p.consumeRequest(isQuiet: true, now: start))
        XCTAssertFalse(p.consumeRequest(isQuiet: true, now: start + 1))
        XCTAssertFalse(p.consumeRequest(isQuiet: true, now: start + 200 * day))
        XCTAssertEqual(defaults.string(forKey: ReviewRequestPolicy.Key.lastAskedVersion), "1.0")
        XCTAssertEqual(defaults.object(forKey: ReviewRequestPolicy.Key.lastAskedDate) as? Date, start)
    }

    func testANewVersionStillWaitsOut120Days() {
        let defaults = freshDefaults()
        XCTAssertTrue(policy(defaults, version: "1.0").consumeRequest(isQuiet: true, now: start))
        let next = ReviewRequestPolicy(defaults: defaults, appVersion: "1.1")
        XCTAssertFalse(next.consumeRequest(isQuiet: true, now: start + 119 * day))
        XCTAssertEqual(defaults.string(forKey: ReviewRequestPolicy.Key.lastAskedVersion), "1.0")
        XCTAssertTrue(next.consumeRequest(isQuiet: true, now: start + 120 * day))
        XCTAssertEqual(defaults.string(forKey: ReviewRequestPolicy.Key.lastAskedVersion), "1.1")
        XCTAssertEqual(defaults.object(forKey: ReviewRequestPolicy.Key.lastAskedDate) as? Date, start + 120 * day)
    }
}

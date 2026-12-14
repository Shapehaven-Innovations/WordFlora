import XCTest
@testable import WordFlora

/// Game Center: the permanent record catalogue, the age and opt-in rules, what is sent, and the model's wiring.
@MainActor
final class GameCenterTests: XCTestCase {
    // MARK: Catalogue (IDs, thresholds and counters are permanent in App Store Connect)

    private struct Record: Decodable {
        let vendorIdentifier: String
        let badge: String
        let tier: Int
        let threshold: Int
        let counter: String
        let points: Int
    }

    /// What App Store Connect holds: `WordFloraTests/game-center-records.json`, a byte-for-byte copy of
    /// docs/setup/game-center-records.json (the docs folder is not in git, and the simulator cannot read it).
    private func records() throws -> [Record] {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "game-center-records", withExtension: "json"))
        return try JSONDecoder().decode([Record].self, from: Data(contentsOf: url))
    }

    func testCatalogueMatchesTheAppStoreConnectRecordsExactly() throws {
        let recs = try records()
        let code = GameCenterPolicy.achievements
        XCTAssertEqual(code.count, recs.count)
        XCTAssertEqual(Set(code.map(\.id)), Set(recs.map(\.vendorIdentifier)))
        let byId = Dictionary(uniqueKeysWithValues: code.map { ($0.id, $0) })
        for r in recs {
            guard let a = byId[r.vendorIdentifier] else { XCTFail("missing \(r.vendorIdentifier)"); continue }
            XCTAssertEqual(a.badge, r.badge, r.vendorIdentifier)
            XCTAssertEqual(a.tier, r.tier, r.vendorIdentifier)
            XCTAssertEqual(a.threshold, r.threshold, r.vendorIdentifier)
            XCTAssertEqual(a.counter.rawValue, r.counter, r.vendorIdentifier)
            XCTAssertEqual(a.points, r.points, r.vendorIdentifier)
        }
    }

    func testCatalogueShape() {
        let code = GameCenterPolicy.achievements
        XCTAssertEqual(code.count, 74)
        XCTAssertEqual(code.map(\.points).reduce(0, +), 925)
        XCTAssertEqual(Set(code.map(\.id)).count, 74, "IDs are unique")
        for a in code {
            XCTAssertTrue(a.id.range(of: #"^wf\.badge\.[a-z_]+\.t[13]$"#, options: .regularExpression) != nil, a.id)
            XCTAssertLessThanOrEqual(a.id.count, 100)
        }
        XCTAssertEqual(GameCenterPolicy.Leaderboard.allCases.map(\.rawValue).sorted(), ["wf.lb.best_streak", "wf.lb.daily_blooms"])
        XCTAssertEqual(GameCenterPolicy.Leaderboard.bestStreak.counter, .streak)
        XCTAssertEqual(GameCenterPolicy.Leaderboard.dailyBlooms.counter, .dailyBloomsDone)
    }

    /// Every badge but Sharer and Lantern Keeper has a bronze and a gold record, with the in-game thresholds.
    func testCatalogueFollowsTheBadgeDefinitions() throws {
        let defs = try BadgeCatalog.load()
        let expected = defs.filter { !GameCenterPolicy.excludedBadges.contains($0.id) }
        XCTAssertEqual(Set(GameCenterPolicy.achievements.map(\.badge)), Set(expected.map(\.id)))
        for d in expected {
            let mine = GameCenterPolicy.achievements.filter { $0.badge == d.id }
            XCTAssertEqual(mine.map(\.tier), [1, 3], d.id)
            XCTAssertEqual(mine.map(\.threshold), [d.thresholds[0], d.thresholds[2]], d.id)
            XCTAssertEqual(mine.first?.counter.rawValue, d.counter, d.id)
        }
    }

    // MARK: Rules

    func testOffForUnderThirteenAndUnknownAge() {
        let table: [(AgeBand?, Bool)] = [(nil, false), (.under13, false), (.thirteenPlus, true), (.eighteenPlus, true)]
        for (band, allowed) in table {
            XCTAssertEqual(GameCenterPolicy.isAvailable(ageBand: band), allowed)
            XCTAssertEqual(GameCenterPolicy.isActive(ageBand: band, enabled: true), allowed)
            XCTAssertFalse(GameCenterPolicy.isActive(ageBand: band, enabled: false), "opt-in")
        }
        XCTAssertFalse(GameCenterPolicy.mayReport(ageBand: .eighteenPlus, enabled: true, quietGarden: true), "Quiet Garden sends nothing")
        XCTAssertTrue(GameCenterPolicy.mayReport(ageBand: .eighteenPlus, enabled: true, quietGarden: false))
    }

    func testNoSignInSheetUnlessThePlayerAsked() {
        XCTAssertFalse(GameCenterPolicy.mayPresentSignIn(userInitiated: false))
        XCTAssertTrue(GameCenterPolicy.mayPresentSignIn(userInitiated: true))
    }

    func testProgressFromBadgeState() {
        var s = BadgeState(defs: [])
        let t = Date(timeIntervalSince1970: 1_780_000_000)
        _ = s.record(.waterings, amount: 30, now: t)
        let p = GameCenterPolicy.achievementProgress(s)
        XCTAssertEqual(p.count, 74)
        XCTAssertEqual(p["wf.badge.green_thumb.t1"], 100)
        XCTAssertEqual(p["wf.badge.green_thumb.t3"] ?? 0, 10, accuracy: 0.001)
        XCTAssertEqual(p["wf.badge.word_whiz.t1"], 0)
        XCTAssertTrue(p.values.allSatisfy { $0 >= 0 && $0 <= 100 })
        // Almost there is never 100.
        _ = s.record(.waterings, amount: 269, now: t)
        XCTAssertEqual(GameCenterPolicy.achievementProgress(s)["wf.badge.green_thumb.t3"], 99)
    }

    func testOnlyRisingProgressIsSentAgain() {
        let now: [String: Double] = ["a": 50, "b": 100, "c": 0, "d": 20]
        let sent: [String: Double] = ["a": 50, "b": 80, "d": 30]
        XCTAssertEqual(GameCenterPolicy.changes(now, since: sent), ["b": 100])
    }

    func testScoresRespectTheStreakSwitch() {
        var s = BadgeState(defs: [])
        let t = Date(timeIntervalSince1970: 1_780_000_000)
        _ = s.record(.streak, value: 9, now: t)
        _ = s.record(.dailyBloomsDone, amount: 4, now: t)
        XCTAssertEqual(GameCenterPolicy.scores(s, showStreak: true), [.bestStreak: 9, .dailyBlooms: 4])
        XCTAssertEqual(GameCenterPolicy.scores(s, showStreak: false), [.dailyBlooms: 4])
        XCTAssertEqual(GameCenterPolicy.scores(BadgeState(defs: []), showStreak: true), [:])
    }

    func testCopyIsKind() {
        for line in GameCenterPolicy.Copy.all { XCTAssertEqual(CopySafety.check(line), [], line) }
    }

    // MARK: Model wiring

    final class FakeGameCenter: GameCenterServing {
        var isAuthenticated = false
        var signInWith: Bool?
        var presentedSignIn = 0
        var authCalls: [Bool] = []
        var reported: [[String: Double]] = []
        var submitted: [[String: Int]] = []
        var accept = true
        var dashboards = 0

        func authenticate(presentSignIn: Bool, onChange: @escaping @MainActor (Bool) -> Void) {
            authCalls.append(presentSignIn)
            if let signInWith { isAuthenticated = signInWith; onChange(signInWith) }
        }
        func report(_ progress: [String: Double]) async -> Bool { reported.append(progress); return accept }
        func submit(_ scores: [String: Int]) async -> Bool { submitted.append(scores); return accept }
        func showDashboard() -> Bool { if isAuthenticated { dashboards += 1 }; return isAuthenticated }
    }

    private func makeApp(age: AgeBand?) throws -> (AppModel, FakeGameCenter) {
        let app = try AppModelTendingTests().makeApp()
        app.settings.ageBand = age
        let fake = FakeGameCenter()
        app.gameCenter = fake
        return (app, fake)
    }

    func testLaunchNeverSignsInWhenOffAndNeverShowsASheet() throws {
        let (app, fake) = try makeApp(age: .eighteenPlus)
        app.gameCenterSceneActive()
        XCTAssertEqual(fake.authCalls, [], "off by default: no sign-in at all")
        app.settings.gameCenterOn = true
        app.gameCenterSceneActive()
        XCTAssertEqual(fake.authCalls, [false], "on: a quiet sign-in, no sheet")
    }

    func testUnderThirteenAndUnknownCannotTurnItOn() throws {
        for age in [nil, AgeBand.under13] {
            let (app, fake) = try makeApp(age: age)
            app.setGameCenter(true)
            XCTAssertFalse(app.settings.gameCenterOn)
            XCTAssertFalse(app.gameCenterAvailable)
            app.gameCenterSceneActive(); app.openGameCenter()
            XCTAssertEqual(fake.authCalls, [])
        }
    }

    func testTurningOnSignsInWithTheSheetAndSendsProgress() async throws {
        let (app, fake) = try makeApp(age: .thirteenPlus)
        app.updateBadges(announce: false) { s, _, t in s.record(.waterings, amount: 30, now: t) }
        fake.signInWith = true
        app.setGameCenter(true)
        XCTAssertEqual(fake.authCalls, [true], "the player's tap may show the sheet")
        await app.syncGameCenter()
        let sent = fake.reported.reduce(into: [String: Double]()) { $0.merge($1) { max($0, $1) } }
        XCTAssertEqual(sent["wf.badge.green_thumb.t1"], 100)
        let before = fake.reported.count
        await app.syncGameCenter()
        XCTAssertEqual(fake.reported.count, before, "nothing new, nothing sent")
    }

    /// Records not live yet (or offline): the report fails, and the same progress is sent again next time.
    func testRefusedReportsAreRetried() async throws {
        let (app, fake) = try makeApp(age: .eighteenPlus)
        app.updateBadges(announce: false) { s, _, t in s.record(.feeds, amount: 30, now: t) }
        app.settings.gameCenterOn = true
        fake.accept = false
        fake.signInWith = true
        app.gameCenterSceneActive()
        await app.syncGameCenter()
        fake.accept = true
        await app.syncGameCenter()
        XCTAssertEqual(fake.reported.last?["wf.badge.feeder.t1"], 100)
    }

    func testOpenGameCenterFallsBackToSignIn() throws {
        let (app, fake) = try makeApp(age: .eighteenPlus)
        app.settings.gameCenterOn = true
        app.openGameCenter()
        XCTAssertEqual(fake.authCalls, [true], "not signed in: the sign-in path")
        fake.isAuthenticated = true
        app.openGameCenter()
        XCTAssertEqual(fake.dashboards, 1)
    }

    func testQuietGardenSendsNothing() async throws {
        let (app, fake) = try makeApp(age: .eighteenPlus)
        app.updateBadges(announce: false) { s, _, t in s.record(.feeds, amount: 30, now: t) }
        app.settings.quietGarden = true
        app.settings.gameCenterOn = true
        fake.signInWith = true
        app.gameCenterSceneActive()
        await app.syncGameCenter()
        XCTAssertEqual(fake.reported, [])
        XCTAssertEqual(fake.submitted, [])
    }
}

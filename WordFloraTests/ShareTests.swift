import XCTest
@testable import WordFlora

final class ShareTests: XCTestCase {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    let day = Date(timeIntervalSince1970: 1_780_000_000)      // 2026-05-28

    func testDailyShareShowsPetalsAndNeverTheWord() {
        let t = DailyShare.text(date: day, calendar: cal, solved: true, petalsRemaining: 5, maxPetals: 8, helpers: 0, word: "LOTUS")
        XCTAssertTrue(t.contains("Daily Bloom")); XCTAssertTrue(t.contains("5/8"))
        XCTAssertFalse(t.uppercased().contains("LOTUS"))
        XCTAssertEqual(t.filter { $0 == "🌸" }.count, 5); XCTAssertEqual(t.filter { $0 == "⚪" }.count, 3)
    }

    func testHelpersAreShownAsSeedlingsAndOmittedWhenNone() {
        let none = DailyShare.text(date: day, calendar: cal, solved: true, petalsRemaining: 8, maxPetals: 8, helpers: 0, word: "ROSE")
        XCTAssertFalse(none.contains("🌱"))
        let two = DailyShare.text(date: day, calendar: cal, solved: true, petalsRemaining: 8, maxPetals: 8, helpers: 2, word: "ROSE")
        XCTAssertTrue(two.contains("🌱 2 helpers"))
        XCTAssertTrue(DailyShare.text(date: day, calendar: cal, solved: true, petalsRemaining: 8, maxPetals: 8, helpers: 1, word: "ROSE").contains("🌱 1 helper"))
    }

    func testRestingRoundsAreSharedKindly() {
        let t = DailyShare.text(date: day, calendar: cal, solved: false, petalsRemaining: 0, maxPetals: 8, helpers: 0, word: "LOTUS")
        XCTAssertTrue(t.contains("resting")); XCTAssertEqual(CopySafety.check(t), [], t)
        XCTAssertFalse(t.contains("0/8"))
    }

    func testShareCopyAlwaysPassesTheLinter() {
        for solved in [true, false] { for p in 0...8 {
            let t = DailyShare.text(date: day, calendar: cal, solved: solved, petalsRemaining: p, maxPetals: 8, helpers: p % 3, word: "FERN")
            XCTAssertEqual(CopySafety.check(t), [], t)
        } }
    }

    func testDateIsInTheSharedHeaderInAStableFormat() {
        let t = DailyShare.text(date: day, calendar: cal, solved: true, petalsRemaining: 8, maxPetals: 8, helpers: 0, word: "FERN")
        XCTAssertTrue(t.hasPrefix("WordFlora Daily Bloom · May 28"), t)
    }

    /// A share can lead to an install: every message that leaves the app carries the App Store link.
    func testEveryShareMessageCarriesTheAppStoreLink() {
        let link = "https://apps.apple.com/app/id6677005015"
        XCTAssertTrue(DailyShare.text(date: day, calendar: cal, solved: true, petalsRemaining: 8, maxPetals: 8, helpers: 0, word: "FERN").hasSuffix("\n" + link))
        for message in [PlantShare.message(plantName: "Rose"), BadgeShare.message(title: "Plant Collector", tier: 3),
                        AppStoreLink.appended(to: WeeklyNoteCopy.caption)] {
            XCTAssertTrue(message.hasSuffix("\n" + link), message)
        }
    }

    func testPlantShareCaptionNamesThePlantAndStaysKind() {
        let c = PlantShare.caption(plantName: "Venus Flytrap")
        XCTAssertEqual(c, "I found a Venus Flytrap in WordFlora!")
        XCTAssertEqual(CopySafety.check(c), [], c)
    }

    /// The caption takes the species name only (no nickname parameter), so a typed plant name never reaches a share.
    func testPlantShareCaptionNeverCarriesATypedName() {
        let plant = PlantCollectible(name: "Rose", botanicalName: "Rosa gallica", botanicalFact: "", level: 1, imageName: "plant_rose")
        plant.nickname = "Rosie"
        XCTAssertEqual(PlantShare.caption(plantName: plant.name), "I found a Rose in WordFlora!")
    }

    // MARK: Daily Bloom picture

    func testDailyCardPetalsAreClamped() {
        XCTAssertEqual(DailyBloomCardCopy.petals(remaining: 5, max: 8), 5)
        XCTAssertEqual(DailyBloomCardCopy.petals(remaining: -3, max: 8), 0)
        XCTAssertEqual(DailyBloomCardCopy.petals(remaining: 12, max: 8), 8)
        XCTAssertEqual(DailyBloomCardCopy.petals(remaining: 3, max: -1), 0)
        XCTAssertEqual(DailyBloomCardCopy.petalLine(remaining: 11, max: 8), "8 of 8 petals kept")
        XCTAssertEqual(DailyBloomCardCopy.petalLine(remaining: -1, max: 8), "0 of 8 petals kept")
    }

    func testDailyCardHelperLine() {
        XCTAssertNil(DailyBloomCardCopy.helperLine(0))
        XCTAssertEqual(DailyBloomCardCopy.helperLine(1), "1 helper")
        XCTAssertEqual(DailyBloomCardCopy.helperLine(3), "3 helpers")
    }

    /// The picture's copy never carries the word (no rule there takes one), and every line passes the copy linter.
    func testDailyCardCopyNeverCarriesTheWordAndStaysKind() {
        var strings = [DailyBloomCardCopy.button, DailyBloomCardCopy.header, DailyBloomCardCopy.tagline,
                       DailyBloomCardCopy.caption(date: day, calendar: cal), DailyShare.dateLine(date: day, calendar: cal)]
        for p in -1...9 { strings.append(DailyBloomCardCopy.petalLine(remaining: p, max: 8)) }
        for h in 0...3 { if let l = DailyBloomCardCopy.helperLine(h) { strings.append(l) } }
        for s in strings {
            for word in ["LOTUS", "FERN", "ROSE"] { XCTAssertFalse(s.uppercased().contains(word), s) }
            XCTAssertEqual(CopySafety.check(s), [], s)
        }
        XCTAssertEqual(DailyBloomCardCopy.caption(date: day, calendar: cal), "My WordFlora Daily Bloom · May 28")
    }

    @MainActor
    func testDailyCardRenders() {
        for p in [0, 4, 8] {
            for h in [0, 2] {
                let card = DailyBloomShareCard(date: day, calendar: cal, petalsRemaining: p, maxPetals: 8, helpers: h)
                XCTAssertNotNil(card.rendered(), "petals \(p), helpers \(h)")
            }
        }
    }

    /// The picture takes only the date, petals and helpers: no word and no name can be handed to it.
    func testDailyCardTakesNoWordOrName() {
        let card = DailyBloomShareCard(date: day, calendar: cal, petalsRemaining: 5, maxPetals: 8, helpers: 1)
        let labels = Mirror(reflecting: card).children.compactMap(\.label)
        XCTAssertEqual(Set(labels).intersection(["word", "name", "plantName", "nickname", "playerName"]), [])
    }

    /// One line for every share out of the app: hidden under 13 and for an unknown age, shown for 13-17 and 18+.
    func testShareGateByAgeBand() {
        let table: [(AgeBand?, Bool)] = [(nil, false), (.under13, false), (.thirteenPlus, true), (.eighteenPlus, true)]
        for (band, allowed) in table {
            XCTAssertEqual(ShareGate.isAllowed(ageBand: band), allowed, "\(String(describing: band))")
            XCTAssertEqual(BadgeShare.isAllowed(ageBand: band), allowed, "badges follow the same line")
        }
    }
}

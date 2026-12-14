import Foundation

/// Where a share sends someone who does not have the app yet.
enum AppStoreLink {
    static let url = "https://apps.apple.com/app/id6677005015"
    static func appended(to message: String) -> String { message + "\n" + url }
}

/// Spoiler-free sharing (spec sections 3, 18): petals as emoji, never letters; a resting round is shared kindly.
enum DailyShare {
    static func text(date: Date, calendar: Calendar, solved: Bool, petalsRemaining: Int, maxPetals: Int, helpers: Int, word: String) -> String {
        var lines = ["WordFlora Daily Bloom · \(dateLine(date: date, calendar: calendar))"]
        if solved {
            let n = max(0, min(maxPetals, petalsRemaining))
            lines.append(String(repeating: "🌸", count: n) + String(repeating: "⚪", count: maxPetals - n) + " \(n)/\(maxPetals) petals")
        } else {
            lines.append("🌿 A resting round today")
        }
        if helpers > 0 { lines.append("🌱 \(helpers) helper\(helpers == 1 ? "" : "s")") }
        return AppStoreLink.appended(to: lines.joined(separator: "\n"))
    }

    /// "May 28": the date on the text share and the picture.
    static func dateLine(date: Date, calendar: Calendar) -> String {
        let f = DateFormatter()
        f.calendar = calendar; f.timeZone = calendar.timeZone; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "MMM d"
        return f.string(from: date)
    }
}

/// The Daily Bloom picture (`DailyBloomShareCard`): the date, the petals kept and the helpers, as in the text share.
/// Nothing here takes the word or a name, so neither can reach the picture or its caption.
enum DailyBloomCardCopy {
    static let button = "Share your Daily Bloom"
    static let header = "WORDFLORA DAILY BLOOM"
    static let tagline = "Guess words. Grow a garden."

    /// The petals kept, held between 0 and the most a flower has.
    static func petals(remaining: Int, max maxPetals: Int) -> Int { Swift.max(0, Swift.min(Swift.max(0, maxPetals), remaining)) }

    /// "5 of 8 petals kept".
    static func petalLine(remaining: Int, max maxPetals: Int) -> String {
        "\(petals(remaining: remaining, max: maxPetals)) of \(Swift.max(0, maxPetals)) petals kept"
    }

    /// "1 helper", "2 helpers", or nothing when no help was used.
    static func helperLine(_ helpers: Int) -> String? { helpers > 0 ? "\(helpers) helper\(helpers == 1 ? "" : "s")" : nil }

    /// "My WordFlora Daily Bloom · May 28".
    static func caption(date: Date, calendar: Calendar) -> String {
        "My WordFlora Daily Bloom · \(DailyShare.dateLine(date: date, calendar: calendar))"
    }
}

/// Every share that leaves the app (Daily Bloom, a plant card, a badge card, the weekly note, a plant fact) uses this one
/// line: hidden for players under 13 and when the age is not known (`ParentalGate.isRequired`).
enum ShareGate {
    static func isAllowed(ageBand: AgeBand?) -> Bool { !ParentalGate.isRequired(ageBand: ageBand) }
}

enum PlantShare {
    /// The species name only: a typed plant name is the player's own and never leaves the device in a share.
    static func caption(plantName: String) -> String { "I found a \(plantName) in WordFlora!" }
    static func message(plantName: String) -> String { AppStoreLink.appended(to: caption(plantName: plantName)) }
}

/// Sharing a badge card (design-preview/brand/v4/badges.html, section 4): a picture of the badge with its name, tier
/// and line, and a plain caption. No name, no handle, no date, nothing about the player.
enum BadgeShare {
    /// Sharing leaves the app: hidden for players under 13 and when the age is not known (`ParentalGate.isRequired`).
    static func isAllowed(ageBand: AgeBand?) -> Bool { ShareGate.isAllowed(ageBand: ageBand) }

    static let button = "Share this badge"
    static let header = "WORDFLORA BADGE"
    static let tagline = "Guess words. Grow a garden."

    /// "Gold Plant Collector badge".
    static func name(title: String, tier: Int) -> String { "\(BadgeMomentCopy.tierName(tier)) \(title) badge" }

    /// "I earned the Gold Plant Collector badge in WordFlora!"
    static func caption(title: String, tier: Int) -> String { "I earned the \(name(title: title, tier: tier)) in WordFlora!" }
    static func message(title: String, tier: Int) -> String { AppStoreLink.appended(to: caption(title: title, tier: tier)) }
}

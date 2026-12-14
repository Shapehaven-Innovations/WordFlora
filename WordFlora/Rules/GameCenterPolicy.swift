import Foundation

/// Game Center (opt-in, 13 and up). The achievement and leaderboard IDs below already exist in App Store Connect and
/// are permanent: never rename one, never change a threshold or a counter (docs/setup/game-center-records.md).
///
/// Rules:
/// - Off for under 13 and an unknown age (`ParentalGate.isRequired`), whatever the toggle says.
/// - Off until the player turns it on in Settings; there is no sign-in sheet at launch.
/// - Nothing is sent in Quiet Garden (no progress, no scores), and the streak board only when streaks are shown.
enum GameCenterPolicy {
    /// One achievement: the bronze (tier 1, 5 points) or gold (tier 3, 20 points) of a badge.
    struct Achievement: Equatable {
        let badge: String
        let tier: Int
        let threshold: Int
        let counter: BadgeCounter

        var id: String { "wf.badge.\(badge).t\(tier)" }
        var points: Int { tier == 3 ? 20 : 5 }
    }

    enum Leaderboard: String, CaseIterable {
        case bestStreak = "wf.lb.best_streak"
        case dailyBlooms = "wf.lb.daily_blooms"

        var counter: BadgeCounter {
            switch self {
            case .bestStreak: .streak
            case .dailyBlooms: .dailyBloomsDone
            }
        }
    }

    /// The 37 badges with a Game Center record (all but Sharer and Lantern Keeper), with their bronze and gold
    /// thresholds as live in App Store Connect.
    private static let badges: [(String, BadgeCounter, Int, Int)] = [
        ("plant_collector", .plantsOwned, 10, 50), ("level_sets", .levelSets, 1, 5), ("rare_finds", .rarePlants, 1, 6),
        ("desert_dweller", .desertPlants, 2, 6), ("water_lover", .waterPlants, 1, 3), ("tree_hugger", .treePlants, 2, 6),
        ("flower_power", .floweringPlants, 5, 30), ("sticker_book", .stickers, 10, 60), ("streak", .streak, 7, 100),
        ("perfect_bloom", .perfectBlooms, 1, 50), ("resurrected", .revives, 1, 15), ("daily_bloom", .dailyBloomsDone, 1, 30),
        ("word_whiz", .wordsSolved, 10, 500), ("steady_hands", .steadySolves, 5, 100), ("level_up", .levelReached, 2, 5),
        ("long_word", .longWords, 3, 50), ("morning_garden", .morningDays, 3, 50), ("weathered", .weathered, 1, 7),
        ("quick_bloom", .quickBlooms, 1, 30), ("first_bloom", .fullBlooms, 1, 20), ("feeder", .feeds, 25, 150),
        ("green_thumb", .waterings, 25, 300), ("master_repotter", .repots, 5, 30), ("pruning_pro", .tidyTrims, 5, 50),
        ("mist_maker", .mistSprays, 10, 100), ("sun_seeker", .suns, 10, 100), ("soil_scientist", .soilMatches, 3, 30),
        ("steady_gardener", .tendDays, 7, 100), ("visitor_friend", .visitorSpecies, 1, 12), ("gentle_net", .gentleHellos, 10, 100),
        ("first_butterfly", .catches, 1, 50), ("dusk_visitor", .duskCatches, 1, 5), ("rare_visitor", .rareSpecies, 1, 3),
        ("wild_discovery", .storiesRead, 1, 15), ("field_notes", .factsRead, 4, 12), ("bee_friend", .beeCatches, 5, 60),
        ("shed_keeper", .shedUpgrades, 3, 12),
    ]

    /// Badges kept off Game Center: Sharer (rewards sharing out of the app) and Lantern Keeper (a season's badge).
    static let excludedBadges: Set<String> = ["sharer", "lantern_keeper"]

    /// All 74 achievements, bronze then gold for each badge.
    static let achievements: [Achievement] = badges.flatMap { b in
        [Achievement(badge: b.0, tier: 1, threshold: b.2, counter: b.1), Achievement(badge: b.0, tier: 3, threshold: b.3, counter: b.1)]
    }

    // MARK: Who and when

    /// Under 13 and an unknown age never see or use Game Center.
    static func isAvailable(ageBand: AgeBand?) -> Bool { !ParentalGate.isRequired(ageBand: ageBand) }

    /// Sign-in and reporting: the age line and the player's own switch.
    static func isActive(ageBand: AgeBand?, enabled: Bool) -> Bool { enabled && isAvailable(ageBand: ageBand) }

    /// Whether anything may be sent right now (Quiet Garden sends nothing).
    static func mayReport(ageBand: AgeBand?, enabled: Bool, quietGarden: Bool) -> Bool {
        isActive(ageBand: ageBand, enabled: enabled) && !quietGarden
    }

    /// The sign-in sheet appears only after the player's own tap (the Settings switch or button), never at launch.
    static func mayPresentSignIn(userInitiated: Bool) -> Bool { userInitiated }

    // MARK: What is sent

    /// Percent complete for every achievement: 100 once the badge's tier is earned (or the count reached), else the
    /// count's share of the threshold, held below 100.
    static func achievementProgress(_ state: BadgeState) -> [String: Double] {
        var out = [String: Double]()
        for a in achievements {
            let count = state.progress(of: a.counter)
            if state.tier(of: a.badge) >= a.tier || count >= a.threshold {
                out[a.id] = 100
            } else {
                out[a.id] = min(99, Double(max(0, count)) * 100 / Double(a.threshold))
            }
        }
        return out
    }

    /// Only the achievements that moved up since the last report (Game Center keeps the highest value anyway).
    static func changes(_ now: [String: Double], since reported: [String: Double]) -> [String: Double] {
        now.filter { id, pct in pct > 0 && pct > (reported[id] ?? 0) }
    }

    /// The leaderboard scores: best streak (only while streaks are shown) and Daily Blooms done (a total).
    static func scores(_ state: BadgeState, showStreak: Bool) -> [Leaderboard: Int] {
        var out = [Leaderboard: Int]()
        for board in Leaderboard.allCases where board != .bestStreak || showStreak {
            let value = state.progress(of: board.counter)
            if value > 0 { out[board] = value }
        }
        return out
    }

    // MARK: Copy

    enum Copy {
        static let section = "Game Center"
        static let toggle = "Use Game Center"
        static let footer = "Sends your badges and two scores, best streak and Daily Blooms, to Game Center. Off unless you turn it on."
        static let signIn = "Sign in to Game Center"
        static let open = "Open Game Center"
        static let signedIn = "Signed in to Game Center"
        /// Under the sign-in button: the system route still works when GameKit offers no sheet (after a cancel).
        static let notSignedIn = "Not signed in yet. If nothing opens, sign in from the Settings app under Game Center."
        static var all: [String] { [section, toggle, footer, signIn, open, signedIn, notSignedIn] }
    }
}

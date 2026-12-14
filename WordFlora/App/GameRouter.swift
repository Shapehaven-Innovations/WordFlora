import SwiftUI

enum GameRoute: Hashable {
    case game(daily: Bool, level: Int?)
    case garden
    case plant(String)          // plantId
    case levelMap
    case settings
    case shed
    case butterfly
    case visitors
    case badges
    case plus
    /// Settings > Plus > Seasons (behind the grown-up question for under 13 and unknown ages).
    case seasons
    case visitorsBook
}

@Observable
final class GameRouter {
    var path: [GameRoute] = []
    func go(_ route: GameRoute) { path.append(route) }
    func home() { path.removeAll() }
    func back() { if !path.isEmpty { path.removeLast() } }
}

extension GameRouter {
    /// The website's universal links (associated domains): https://shapehaveninnovations.com/wordflora and
    /// /wordflora/daily, with or without www.
    static let webHosts: Set<String> = ["shapehaveninnovations.com", "www.shapehaveninnovations.com"]

    /// Deep links from the widget: wordflora://plant/<plantId> and wordflora://play. Universal links: /wordflora opens
    /// Home, /wordflora/daily opens the Daily Bloom when `dailyAvailable` (unlocked and not done today), else Home.
    func open(_ url: URL, dailyAvailable: Bool = false) {
        if url.scheme?.lowercased() == "https" { openWeb(url, dailyAvailable: dailyAvailable); return }
        guard url.scheme == "wordflora" else { return }
        home()
        switch url.host {
        case "plant":
            let id = url.pathComponents.dropFirst().first ?? ""
            go(.garden)
            if !id.isEmpty { go(.plant(id)) }
        case "play": go(.game(daily: false, level: nil))
        default: break
        }
    }

    private func openWeb(_ url: URL, dailyAvailable: Bool) {
        guard let host = url.host?.lowercased(), Self.webHosts.contains(host) else { return }
        let parts = url.pathComponents.filter { $0 != "/" }.map { $0.lowercased() }
        guard parts.first == "wordflora" else { return }
        home()
        if parts.count == 2, parts[1] == "daily", dailyAvailable { go(.game(daily: true, level: nil)) }
    }
}

import GameKit
import UIKit

/// What the app needs from Game Center, so the model can be tested without GameKit.
@MainActor
protocol GameCenterServing: AnyObject {
    var isAuthenticated: Bool { get }
    /// Signs in quietly. The sign-in sheet is shown only when `presentSignIn` is true (the player's own tap); otherwise
    /// it is kept for the Settings button. `onChange` runs whenever the signed-in state may have changed.
    func authenticate(presentSignIn: Bool, onChange: @escaping @MainActor (Bool) -> Void)
    /// Reports achievement progress (ID to percent). Returns false if Game Center refused it (for example, records
    /// not live yet, or offline); the caller tries again on the next sync.
    func report(_ progress: [String: Double]) async -> Bool
    /// Submits leaderboard scores (ID to value).
    func submit(_ scores: [String: Int]) async -> Bool
    /// Opens the Game Center dashboard; false if it could not (not signed in).
    @discardableResult func showDashboard() -> Bool
}

/// GameKit behind `GameCenterServing`. Never sets the authenticate handler at launch unless the player turned Game
/// Center on; never presents a sheet the player did not ask for.
@MainActor
final class GameCenterService: GameCenterServing {
    private(set) var isAuthenticated = false
    private var handlerSet = false
    private var presentNext = false
    /// The sign-in sheet GameKit handed over while the player had not asked for it.
    private var heldSignIn: UIViewController?
    private var onChange: (@MainActor (Bool) -> Void)?

    func authenticate(presentSignIn: Bool, onChange: @escaping @MainActor (Bool) -> Void) {
        self.onChange = onChange
        if presentSignIn, let held = heldSignIn {
            heldSignIn = nil
            present(held)
            return
        }
        presentNext = presentSignIn
        guard !handlerSet else {
            isAuthenticated = GKLocalPlayer.local.isAuthenticated
            onChange(isAuthenticated)
            return
        }
        handlerSet = true
        GKLocalPlayer.local.authenticateHandler = { [weak self] viewController, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let viewController {
                    if self.presentNext { self.presentNext = false; self.present(viewController) } else { self.heldSignIn = viewController }
                }
                self.isAuthenticated = GKLocalPlayer.local.isAuthenticated
                if self.isAuthenticated { self.heldSignIn = nil }
                self.onChange?(self.isAuthenticated)
            }
        }
    }

    func report(_ progress: [String: Double]) async -> Bool {
        guard GKLocalPlayer.local.isAuthenticated, !progress.isEmpty else { return false }
        let achievements = progress.sorted { $0.key < $1.key }.map { id, pct in
            let a = GKAchievement(identifier: id)
            a.percentComplete = pct
            a.showsCompletionBanner = pct >= 100
            return a
        }
        do { try await GKAchievement.report(achievements); return true } catch { return false }
    }

    func submit(_ scores: [String: Int]) async -> Bool {
        guard GKLocalPlayer.local.isAuthenticated, !scores.isEmpty else { return false }
        var ok = true
        for (id, value) in scores.sorted(by: { $0.key < $1.key }) {
            do {
                try await GKLeaderboard.submitScore(value, context: 0, player: GKLocalPlayer.local, leaderboardIDs: [id])
            } catch { ok = false }
        }
        return ok
    }

    @discardableResult
    func showDashboard() -> Bool {
        guard GKLocalPlayer.local.isAuthenticated else { return false }
        GKAccessPoint.shared.trigger(state: .dashboard) {}
        return true
    }

    private func present(_ viewController: UIViewController) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard var top = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        top.present(viewController, animated: true)
    }
}

import Foundation

/// Game Center wiring (`GameCenterPolicy`). Off unless the player turns it on in Settings, never under 13 or for an
/// unknown age, never a sign-in sheet at launch. Badge progress and the two scores are sent after the badges change.
extension AppModel {
    /// The Settings section shows (13 and up).
    var gameCenterAvailable: Bool { GameCenterPolicy.isAvailable(ageBand: settings.ageBand) }

    /// Turned on and allowed for this age.
    var gameCenterActive: Bool { GameCenterPolicy.isActive(ageBand: settings.ageBand, enabled: settings.gameCenterOn) }

    /// At launch and on each return: signs in quietly if Game Center is on. GameKit's own sheet, if it offers one, is
    /// kept for the Settings button and never shown here.
    func gameCenterSceneActive() {
        guard gameCenterActive else { return }
        gameCenter.authenticate(presentSignIn: GameCenterPolicy.mayPresentSignIn(userInitiated: false)) { [weak self] signedIn in
            self?.gameCenterAuthChanged(signedIn)
        }
    }

    /// The Settings switch.
    func setGameCenter(_ on: Bool) {
        settings.gameCenterOn = on && gameCenterAvailable
        if settings.gameCenterOn { signInToGameCenter() }
    }

    /// The player's own tap: the sign-in sheet may show.
    func signInToGameCenter() {
        guard gameCenterActive else { return }
        gameCenter.authenticate(presentSignIn: GameCenterPolicy.mayPresentSignIn(userInitiated: true)) { [weak self] signedIn in
            self?.gameCenterAuthChanged(signedIn)
        }
    }

    /// Settings' "Open Game Center": the dashboard when signed in, else the sign-in again. It works whether or not
    /// the achievements and leaderboards are live yet.
    func openGameCenter() {
        guard gameCenterActive else { return }
        if !gameCenter.showDashboard() { signInToGameCenter() }
    }

    func gameCenterAuthChanged(_ signedIn: Bool) {
        gameCenterSignedIn = signedIn
        if signedIn { Task { await syncGameCenter() } }
    }

    /// Called whenever the badge state changes: one sync a moment later, not one per step.
    func gameCenterBadgesChanged() {
        guard gameCenterSignedIn, gameCenterActive else { return }
        gameCenterSyncTask?.cancel()
        gameCenterSyncTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await self?.syncGameCenter()
        }
    }

    /// Sends what moved since the last report. Anything Game Center refuses (offline, or records not live yet) is
    /// sent again on the next sync.
    func syncGameCenter() async {
        guard gameCenterSignedIn,
              GameCenterPolicy.mayReport(ageBand: settings.ageBand, enabled: settings.gameCenterOn, quietGarden: settings.quietGarden)
        else { return }
        let progress = GameCenterPolicy.changes(GameCenterPolicy.achievementProgress(badges), since: gameCenterReported)
        if !progress.isEmpty, await gameCenter.report(progress) {
            gameCenterReported.merge(progress) { max($0, $1) }
        }
        let scores = Dictionary(uniqueKeysWithValues: GameCenterPolicy.scores(badges, showStreak: settings.showStreak)
            .map { ($0.key.rawValue, $0.value) })
            .filter { id, value in value > (gameCenterScoresSent[id] ?? 0) }
        if !scores.isEmpty, await gameCenter.submit(scores) {
            gameCenterScoresSent.merge(scores) { max($0, $1) }
        }
    }
}

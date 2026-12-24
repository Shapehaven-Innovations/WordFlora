import SwiftUI
import StoreKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(GameRouter.self) private var router
    @State private var reminderDenied = false
    @State private var restoring = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.requestReview) private var requestReview
    @Environment(\.scenePhase) private var scenePhase
    @State private var restoreMessage: String?
    @State private var exportDoc: GardenBackupDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var backupMessage: (text: String, ok: Bool)?
    @State private var showGuide = false
    @State private var seasonsGate: ParentalGate.Challenge?

    var body: some View {
        @Bindable var s = app.settings
        Form {
            Section("Play") {
                Picker("Word difficulty", selection: $s.difficulty) {
                    Text("Auto").tag(AppSettings.Difficulty.auto)
                    Text("Gentle").tag(AppSettings.Difficulty.gentle)
                    Text("Standard").tag(AppSettings.Difficulty.standard)
                    Text("Tricky").tag(AppSettings.Difficulty.tricky)
                }
                // Speed bloom: 13+ only, Calm and Quiet Garden off; off by default and never suggested anywhere else.
                if SpeedBloom.isOffered(ageBand: s.ageBand, calmMode: s.calmMode, quietGarden: s.quietGarden) {
                    Toggle(SpeedBloomCopy.toggle, isOn: $s.speedBloomOn).accessibilityIdentifier("settings.speedBloom")
                    if s.speedBloomOn {
                        Toggle(SpeedBloomCopy.extraTime, isOn: $s.speedBloomExtraTime)
                            .accessibilityHint(SpeedBloomCopy.extraTimeHint)
                            .accessibilityIdentifier("settings.speedBloomExtraTime")
                    }
                    Text(SpeedBloomCopy.footnote).font(Theme.font(.footnote)).foregroundStyle(Color.secondaryText)
                        .accessibilityIdentifier("settings.speedBloomNote")
                }
            }
            Section(GuideCopy.UI.settingsHeader) {
                Button { showGuide = true } label: { Label(GuideCopy.UI.settingsRow, systemImage: "book.pages") }
                    .accessibilityIdentifier("settings.showGuide")
                Text(GuideCopy.UI.settingsFoot).font(Theme.font(.footnote)).foregroundStyle(Color.secondaryText)
            }
            Section("Comfort") {
                Toggle("Sound", isOn: $s.soundOn).onChange(of: s.soundOn) { _, v in app.game.soundEnabled = v; app.updateAmbience() }
                Toggle("Garden ambience", isOn: $s.ambienceOn).onChange(of: s.ambienceOn) { _, _ in app.updateAmbience() }
                Toggle("Haptics", isOn: $s.hapticsOn)
                Toggle("Calm mode", isOn: $s.calmMode)
                Toggle("Quiet Garden", isOn: $s.quietGarden)
                Text("Calm mode removes the thirsty look and halves celebrations. Quiet Garden hides counters and wait times so tending is just relaxing.")
                    .font(Theme.font(.footnote)).foregroundStyle(Color.secondaryText)
            }
            GardenWeatherSettingsSection()
            Section("Reminders") {
                Toggle("Gentle daily reminder", isOn: Binding(
                    get: { s.remindMe },
                    set: { on in
                        if on { Task { reminderDenied = !(await app.enableReminders()) } } else { app.disableReminders(); reminderDenied = false }
                    }))
                if s.remindMe {
                    DatePicker("Time", selection: Binding(
                        get: { Calendar.current.date(bySettingHour: s.reminderHour, minute: s.reminderMinute, second: 0, of: .now) ?? .now },
                        set: { d in
                            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                            s.reminderHour = min(20, max(8, c.hour ?? 17)); s.reminderMinute = c.minute ?? 0
                            app.refreshReminders()
                        }), displayedComponents: .hourAndMinute)
                }
                Text("At most one a day, never at night, and they stop on their own if you take a break.").font(Theme.font(.footnote)).foregroundStyle(Color.secondaryText)
                if reminderDenied { Text("Notifications are off for WordFlora. You can allow them in your device settings.").font(.footnote).foregroundStyle(Color.appDanger) }
            }
            // Light and dark follow the system (owner ruling 2026-11-07): no theme picker.
            Section("Garden") {
                Toggle("Show everything", isOn: $s.showEverything)
            }
            // Game Center: 13 and up only, off until turned on here; the sign-in sheet only after this tap.
            if app.gameCenterAvailable { gameCenterSection }
            Section(PlusEntry.purchasesTitle) {
                // Once Plus is on the row says so, with the plan ("WordFlora Plus is on · Paid once"), for every age.
                let state = app.entitlements.state
                Button { router.go(.plus) } label: {
                    // Side by side, the plan under the title at the accessibility sizes.
                    let rowLayout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
                    rowLayout {
                        Label(PlusEntry.rowTitle(ageBand: s.ageBand, hasPlus: state.hasPlus), systemImage: "sparkles")
                            .fixedSize(horizontal: false, vertical: true)
                        if state.hasPlus, let short = PaywallCopy.planShort(state) {
                            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                            Text(short).foregroundStyle(Color.secondaryText)
                        }
                    }
                }
                .accessibilityIdentifier("settings.plus")
                // Seasons: only while a pack is live (offered or owned); behind the grown-up question for under 13.
                if PackCatalog.all.contains(where: { app.entitlements.packIsLive($0.id) }) {
                    Button { openSeasons() } label: {
                        Label { Text(PackCatalog.Copy.seasonsTitle) } icon: {
                            Image("seasons-row-glyph").renderingMode(.template).resizable().scaledToFit()
                                .frame(width: 22, height: 22)
                        }
                    }
                    .accessibilityIdentifier("settings.seasons")
                }
                // The app's one Restore purchases (owner, 2026-11-07): Plus and season packs. Never behind the
                // grown-up question, since it never charges.
                Button { restorePurchases() } label: {
                    HStack(spacing: 8) {
                        Label(PaywallCopy.restore, systemImage: "arrow.clockwise")
                        if restoring { Spacer(minLength: 8); ProgressView().accessibilityHidden(true) }
                    }
                }
                .disabled(restoring)
                .accessibilityIdentifier("settings.restore")
                if let restoreMessage {
                    Text(restoreMessage).font(Theme.font(.callout, weight: .semibold)).foregroundStyle(Color.appPrimaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("settings.restoreMessage")
                }
                // Only with a live subscription (none for the one-time Plus alone or a free player); behind the grown-up
                // question for under 13 and unknown ages, like every link that leaves the app.
                if state.hasActiveSubscription {
                    GatedLink("Manage subscription", url: Links.manageSubscriptions, systemImage: "creditcard")
                        .accessibilityIdentifier("settings.manageSubscription")
                }
                FamilyShareNudgeRow()
                // Not before StoreKit has answered, so a paying player never sees "comes with Plus" for a moment at launch.
                if app.entitlements.hasLoaded { cloudRow }
            }
            Section("Your garden") {
                Button { prepareBackup() } label: { Label(GardenBackup.Copy.backupTitle, systemImage: "square.and.arrow.up") }
                Button { importing = true } label: { Label(GardenBackup.Copy.restoreTitle, systemImage: "square.and.arrow.down") }
                Text(GardenBackup.Copy.footnote).font(Theme.font(.footnote)).foregroundStyle(Color.secondaryText)
                if let m = backupMessage {
                    Text(m.text).font(.footnote).foregroundStyle(m.ok ? Color.successText : Color.appDanger)
                        .accessibilityIdentifier("backup-message")
                }
            }
            // On a Mac there are no ads, so the section is only the privacy policy.
            Section(AppPlatform.isMac ? "Privacy" : "Privacy and ads") {
                if !AppPlatform.isMac { GatedLink("Report an ad", url: Links.reportAd) }
                GatedLink("Privacy Policy", url: Links.privacy)
                if app.ads.privacyOptionsRequired {
                    Button("Ad privacy choices") { Task { await app.ads.presentPrivacyOptions() } }
                }
            }
            Section("About") {
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                GatedLink("Rate WordFlora", url: Self.writeReviewURL, systemImage: "star")
                    .accessibilityIdentifier("settings.rate")
            }
        }
        .fileExporter(isPresented: $exporting, document: exportDoc, contentType: .json,
                      defaultFilename: GardenBackup.filename(for: .now)) { result in
            if case .success = result { backupMessage = (GardenBackup.Copy.backedUp, true) }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            restore(from: url)
        }
        .fullScreenCover(isPresented: $showGuide) {
            GuideView(mode: .replay) { showGuide = false }
                .environment(app)
        }
        .task { requestReviewIfAllowed() }
        // Not in UI tests: they choose whether the store offers the pack (`-uitest-prices`).
        .task { if !CommandLine.arguments.contains("-uitest") { await app.entitlements.loadPackProductsIfMissing() } }
        .readableFormMargins()
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .iPadBarBackground()
        .sheet(item: $seasonsGate) { challenge in
            ParentalGateSheet(challenge: challenge, onPass: { seasonsGate = nil; router.go(.seasons) }, onCancel: { seasonsGate = nil })
        }
    }

    private static let writeReviewURL = URL(string: "https://apps.apple.com/app/id6677005015?action=write-review")!

    /// Asks for a rating when Settings opens, only with nothing running; `ReviewRequestPolicy` holds the launch and throttle rules.
    private func requestReviewIfAllowed() {
        guard scenePhase == .active,
              app.consumeReviewRequest(roundInProgress: router.path.contains { if case .game = $0 { true } else { false } },
                                       purchaseInProgress: restoring || app.entitlements.isTransacting) else { return }
        requestReview()
    }

    /// One sync at a time, then one line under the row, read to VoiceOver.
    private func restorePurchases() {
        guard !restoring else { return }
        restoring = true; restoreMessage = nil
        Task {
            let reached = await app.entitlements.restore()
            app.updateSyncFlag()
            restoring = false
            let state = app.entitlements.state
            let line = PaywallCopy.restoreLine(reached: reached, found: state.hasPlus || !state.ownedPacks.isEmpty)
            restoreMessage = line
            AccessibilityNotification.Announcement(line).post()
        }
    }

    /// iCloud sync as a status row (not a caption), for everyone: on, starts next time, comes with Plus, needs a sign-in, or
    /// unavailable, with what to do and, when this launch syncs, "Synced 5 minutes ago" (docs/pm/plus-flow-fable-review.md N4).
    private var cloudRow: some View {
        let status = app.cloudSyncStatus
        // The small print sits in the label's text column, under the title (not at the row's edge).
        return Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(status.title).font(Theme.font(.body)).foregroundStyle(Color.appPrimaryText)
                    .fixedSize(horizontal: false, vertical: true)
                if status == .on, let at = app.cloudSync?.syncedAt {
                    Text(CloudSyncStatus.Copy.synced(at)).font(Theme.font(.footnote)).foregroundStyle(Color.secondaryText)
                        .accessibilityIdentifier("settings.cloudSync.synced")
                }
                if let note = status.footnote {
                    Text(note).font(Theme.font(.footnote)).foregroundStyle(Color.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } icon: {
            Image(systemName: status.symbol).foregroundStyle(Color.appPrimaryText)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings.cloudSync")
    }

    private var gameCenterSection: some View {
        Section(GameCenterPolicy.Copy.section) {
            Toggle(GameCenterPolicy.Copy.toggle, isOn: Binding(get: { app.settings.gameCenterOn }, set: { app.setGameCenter($0) }))
                .accessibilityIdentifier("settings.gameCenter")
            if app.settings.gameCenterOn {
                if app.gameCenterSignedIn {
                    Button { app.openGameCenter() } label: { Label(GameCenterPolicy.Copy.open, systemImage: "gamecontroller") }
                        .accessibilityIdentifier("settings.gameCenterOpen")
                    Text(GameCenterPolicy.Copy.signedIn).font(Theme.font(.footnote)).foregroundStyle(Color.secondaryText)
                } else {
                    Button { app.signInToGameCenter() } label: { Label(GameCenterPolicy.Copy.signIn, systemImage: "person.crop.circle") }
                        .accessibilityIdentifier("settings.gameCenterSignIn")
                    Text(GameCenterPolicy.Copy.notSignedIn).font(Theme.font(.footnote)).foregroundStyle(Color.secondaryText)
                }
            }
            Text(GameCenterPolicy.Copy.footer).font(Theme.font(.footnote)).foregroundStyle(Color.secondaryText)
        }
    }

    private func openSeasons() {
        if ParentalGate.isRequired(ageBand: app.settings.ageBand) {
            seasonsGate = ParentalGate.challenge(seed: UInt64(Date().timeIntervalSince1970))
        } else { router.go(.seasons) }
    }

    private func prepareBackup() {
        guard let data = try? GardenBackup.make(context: app.context, now: .now).encoded() else { return }
        exportDoc = GardenBackupDocument(data: data)
        exporting = true
    }

    private func restore(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { backupMessage = (GardenBackup.ImportError.unreadable.message, false); return }
        switch app.restoreGarden(from: data) {
        case .success: backupMessage = (GardenBackup.Copy.restored, true)
        case .failure(let e): backupMessage = (e.message, false)
        }
    }
}

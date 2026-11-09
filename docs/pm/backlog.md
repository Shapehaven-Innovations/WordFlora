# Backlog (owner, 2026-11-06)

Items here are parked, not cut. Each needs the owner's go before it is built.

## Growing app icon (owner: backlog)
- iOS cannot animate a third-party Home Screen icon. Alternate icons can be swapped (`setAlternateIconName`), which
  always shows a system alert.
- Idea: a seedling / bud / bloom icon set the player picks in Settings (never switched automatically).
- Needs new icon art per stage; effort small plus art. Target 1.1.

## From the plant-interaction research (docs/research/plant-attachment.md)
- Living Touch full version (CoreHaptics purr per personality), Garden Memory (10 memories per plant), Tilt garden,
  Siri "say hello to Daisy", Say it to me (parent-gated, on-device speech). Skip AR.

## From the monetization exploration (docs/research/monetization-majors.md)
- Lifetime "Plus Forever" $34.99, seasonal packs, mediation (dropped 2026-11-07: AppLovin not accepting publishers), offer-code redeem row, classroom edition as a
  separate app (no-go now). Owner decides each.

## Badge mechanics (docs/pm/badge-mechanics.md; Fable rulings 2026-11-06, none in the first release)
- 1.1, in this order: Field Notes (mark on "I read it!" or didFinish, never on page open), Gentle Net (resting visitor,
  land chance 1 in 3, one resting visitor on screen at a time), Pruning Pro (faded bloom only, no shaggy sprig),
  Mist Maker (new field `PlantCollectible.lastMistedAt: Date?`, approved by Fable; copy the lastPrunedAt pattern).
- 1.2: Wild Discovery, after a mockup; cut the list to 10 wildflowers with facts already sourced.
- About 10 days in total. Owner approval needed before starting.

## 1.1 ideas collected 2026-11-07/08 (parked, owner go needed for each)
- Subscriber-to-Plus-Forever upgrade path on the Plus page.
- Read the trial length from the store offer instead of fixed copy.
- Real first-met date per visitor.
- A Stop state for Listen.
- "Talk together" questions for under-13s.
- Garden postcard image share (13 and up).
- Widget states per weather.
- First-bloom ceremony.
- Sunday thank-you letters from plants.
- Petal song echo.
- SPM split of `Rules/` so unit tests run without a simulator.
- Weather sounds resume after an interruption and stop on headphone unplug.
- Garden bed ramp-in (the garden bed starts at full level with no ramp).
- Calm trims the effect volumes (master 0.8 to about 0.57).
- Ads: Unity Ads bidder, a rewarded value test, the Declared Age Range API.

- Gate: post a VoiceOver announcement when the wrong-answer line appears (PlusView.swift ~377) (1.1, from G6 fixes review).
- Shed: the zero-height sponsored-section spacer adds a 12 pt gap at the bottom when an ad is present; move the .task to ShedView or pad -12 (1.1, cosmetic).

## Plus (owner, 2026-11-08)
- Plus page after purchase: a more modern, tasteful confirmation (deferred to 1.1).

- Release hygiene: 12 `-uitest-*` launch-argument names are still read in Release builds (WordFloraApp.swift:309, KeyboardView.swift:55, IntroBloomView, GameView:38, OnboardingView:42, TendAnimationView:115, BadgeMomentView, weather override in AppModel:47 and AppModel+WeatherHelpers:21): users cannot pass launch arguments, so harmless, but wrap each in #if DEBUG via one LaunchFlags helper (1.1).

## iPad layout, cosmetic (G6 iPad mini / Air 11 check, 2026-11-09; nothing clipped or overflowing)
- Badge detail sheet on iPad: the system form sheet keeps its default height, so the card sits in the top half with empty space under Done (both orientations). Size the sheet to its content (`presentationSizing(.fitted)` on iOS 18+, detents otherwise) (1.1).
- Wake sheet on iPad landscape: iPadOS 26 shows a medium-detent sheet as a floating panel anchored bottom-left rather than centred (portrait: centred at the bottom; content whole either way). Consider detents only in compact width so iPad gets a centred form sheet (1.1).

## iPad v2 performance and cleanliness (review 2026-11-09, docs/pm/v2-performance-review.md; none applied before the 19:00 submit)
- Home `scrollHeight`: gate the `onGeometryChange` state write on `sizeClass == .regular` so iPhone stops paying a second body pass (medium, item 1). Done for Garden, Shed, Visitors, Badges and Pots before the submit (visual agent, 16:05).
- iPad grids lay out twice at open (3 columns, then the measured count): seed the column width from the window once (low, item 2).
- Glasshouse shelf uses `regular:` without `width:`, so on a 13-inch landscape it has 3 cards a row under a 5-card ladder (low, item 3).
- GardenView sets the toolbar background twice when the Frost scene is on on iPad (`iPadBarBackground` + `SceneBar`) (low, item 4).
- `testIPadTour` adds up to 20 minutes to an iPad UI-test run: separate test plan or CI skip (low, item 5).
- Crown glow `blur(radius: 30)` -> `RadialGradient` (low, item 7); stale "applied on full-screen covers" comment on `IPadScaleRoot` (item 9).
- Measure: Animation Hitches and Time Profiler on Home, Garden, Game for iPhone and iPad; launch metric before/after v2 (needs a free simulator).
- `design-preview/ipad-layout/` (3.1 MB, 53 JPEGs) is untracked: commit as evidence or move under docs/pm/evidence-g6/ (item 14).

## iPad v2 review, low items (PM review docs/pm/ipad-visual-review.md, 2026-11-09; deferred at the 16:40 cutoff)
- L1 Plant page name-story chips ("day's eye" -> "Daisy") stack with the arrow on its own line at xxxLarge even on the wide iPad card: keep one row when the width allows (1.1).
- L2 Garden in 13-inch landscape: consider 6 columns (now up to 5 by measured width) (1.1).
- L4 Dark Garden: "Not found yet" silhouettes are faint on the dark cards: lighten the tint to about 3:1 (1.1).
- L5 Grand Garden and Guide portrait on a 13-inch leave the lower third empty (optional, 1.1).
- iPad mini landscape plant page: the 380 pt stage and the tend row fill the screen, so the pot sits under the row until scrolled: size the stage by the window height (1.1).
- Frost & Lantern plant cards over the scene are a plain colour at 0.92 (owner: "a tad translucent"); revisit the value on device in both appearances (1.1).
- iPad Shed tool cards at accessibility sizes (ship-gate audit, 2026-11-09): 'Sun lamp' label reads as clipped at AX L; 'Trowel', '0 shed points' and 'Earn more in the butterfly game.' read as Dynamic Type partially unsupported at AX L/XXXL (TendingUITests shed audits on iPad 13). Give each card label .frame(maxWidth: .infinity) and let the card grow (1.1).
- TendingUITests on iPad: tile height 115 vs the iPhone's 108, tend-row width vs window, pot-hint position are iPhone assumptions; make them size-class aware (test-only, 1.1).
- FrostLanternUITests.testSceneAuditsLightAndDarkAtAXXXL flakes under load (whole-screen Dynamic Type burst over the animating scene): launch the audit with -uitest-reduce-motion (test-only, 1.1).
- DailyQuestUITests settings-restore audit: wait for the Settings list to settle after the cloud row is inserted before auditing (test-only, 1.1).

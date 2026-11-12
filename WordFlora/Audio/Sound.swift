import Foundation
import AVFoundation

/// One small sound layer for the whole app (spec sections 5b, 19; docs/research/audio-feedback.md).
/// Sounds are optional, respect the silent switch (ambient session), mix with the player's own audio, and every
/// event has exactly one sound. The candidates are the audio designer's recommended set; swapping a pick is a
/// one-line change below plus the file in Resources/Sounds.
enum SoundEvent: CaseIterable {
    case key, correct, wrong, word, earned, levelUp, rest, wake, water, soil, sun, snip, butterfly
    case badgeBronze, badgeSilver, badgeGold, button, ambient, thunder, mist

    static func badge(tier: Int) -> SoundEvent {
        switch tier { case 2: return .badgeSilver; case 3...: return .badgeGold; default: return .badgeBronze }
    }
}

struct SoundSpec {
    var file: String
    var ext: String
    /// Correction toward about -20 LUFS, measured by the audio designer. Players can only attenuate, so boosts are capped.
    var gainDb: Float
    /// Lowers the ambient bed while this sound plays (the long, low thunder roll would muddy it).
    var ducksAmbient = false
}

enum SoundCatalog {
    static let specs: [SoundEvent: SoundSpec] = [
        .key: SoundSpec(file: "wf-key", ext: "m4a", gainDb: -5.8),
        .correct: SoundSpec(file: "wf-correct", ext: "m4a", gainDb: -4.7),
        .wrong: SoundSpec(file: "wf-wrong", ext: "m4a", gainDb: -1.7),
        .word: SoundSpec(file: "wf-word", ext: "m4a", gainDb: -3.4),
        .earned: SoundSpec(file: "wf-earned", ext: "m4a", gainDb: -4.5),
        .levelUp: SoundSpec(file: "wf-levelUp", ext: "m4a", gainDb: -3.8),
        .rest: SoundSpec(file: "wf-rest", ext: "m4a", gainDb: -4.7),
        .wake: SoundSpec(file: "wf-wake", ext: "m4a", gainDb: -4.1),
        .water: SoundSpec(file: "wf-water", ext: "m4a", gainDb: -5.6),
        .soil: SoundSpec(file: "wf-soil", ext: "m4a", gainDb: -3.3),
        .sun: SoundSpec(file: "wf-sun", ext: "m4a", gainDb: -4.4),
        .snip: SoundSpec(file: "wf-snip", ext: "m4a", gainDb: 0),       // the +0.9 boost dropped (audio rulings)
        .butterfly: SoundSpec(file: "wf-butterfly", ext: "m4a", gainDb: -5.9),
        .badgeBronze: SoundSpec(file: "wf-badgeBronze", ext: "m4a", gainDb: -2.5),
        .badgeSilver: SoundSpec(file: "wf-badgeSilver", ext: "m4a", gainDb: -3.5),
        .badgeGold: SoundSpec(file: "wf-badgeGold", ext: "m4a", gainDb: -3.8),
        .button: SoundSpec(file: "wf-button", ext: "m4a", gainDb: -5.9),
        .ambient: SoundSpec(file: "wf-ambient", ext: "caf", gainDb: -0.6),
        // Procedural (tools/make_thunder.py), about -26 LUFS: kept well under the action sounds on purpose, never boosted.
        .thunder: SoundSpec(file: "wf-thunder", ext: "m4a", gainDb: 0, ducksAmbient: true),
        // Procedural (tools/make_mist_hiss.py), about -28 LUFS in-app: a quiet airy spray, never boosted.
        .mist: SoundSpec(file: "wf-mist-hiss", ext: "m4a", gainDb: 0),
    ]

    static let ambientVolume: Float = 0.25

    static func url(for event: SoundEvent, bundle: Bundle = .main) -> URL? {
        guard let s = specs[event] else { return nil }
        return bundle.url(forResource: s.file, withExtension: s.ext)
    }

    static func volume(for event: SoundEvent, master: Float) -> Float {
        let gain = specs[event]?.gainDb ?? 0
        return min(1.0, max(0, master * Float(pow(10.0, Double(gain) / 20.0))))
    }
}

@MainActor
protocol SoundPlaying: AnyObject {
    var enabled: Bool { get set }
    /// `volume` (0...1) scales the event's catalog level, for sounds meant to sit lower than usual.
    func play(_ event: SoundEvent, volume: Float)
}

extension SoundPlaying {
    func play(_ event: SoundEvent) { play(event, volume: 1) }
}

/// Why the ambient bed is lowered. It comes back only when no reason is left.
struct DuckState: Equatable {
    enum Reason { case readAloud, thunder, weather }
    private(set) var readAloud = false
    private(set) var thunder = false
    /// A weather bed is playing (docs/pm/endgame-events-audio-plan.md: the garden bed sits under it).
    private(set) var weather = false
    var ducked: Bool { readAloud || thunder || weather }

    /// Sets one reason; returns the new ducked state when it changed, nil when nothing needs doing.
    mutating func set(_ reason: Reason, _ on: Bool) -> Bool? {
        let before = ducked
        switch reason { case .readAloud: readAloud = on; case .thunder: thunder = on; case .weather: weather = on }
        return ducked == before ? nil : ducked
    }
}

@MainActor
final class SoundPlayer: SoundPlaying {
    static let shared = SoundPlayer()

    var enabled = true { didSet { if !enabled { stopAmbient(); cancelThunderDuck(); WeatherSoundPlayer.shared.stopAll() } } }
    var master: Float = 0.8
    private(set) var playCount = 0
    private var players: [SoundEvent: AVAudioPlayer] = [:]
    private var ambient: AVAudioPlayer?
    private var unduck: DispatchWorkItem?
    private var duck = DuckState()

    struct Jitter { var volumeScale: Float; var rate: Float }

    /// Tiny per-play variation (volume ±5%, pitch ±3%) so repeated sounds don't tire the ear.
    static func jitter(seed: UInt64) -> Jitter {
        var rng = SplitMix64(seed: seed)
        let a = Double(rng.next() % 1000) / 1000, b = Double(rng.next() % 1000) / 1000
        return Jitter(volumeScale: Float(0.95 + a * 0.10), rate: Float(0.97 + b * 0.06))
    }

    /// Ambient: obeys the silent switch and mixes with the player's own music or podcast. Off the main thread: the
    /// session warned that activating it there can stall the UI (it is thread-safe; a player activates it anyway).
    /// `offMain: false` (Read aloud handing back): at once, so a next `speak` cannot be overtaken by it.
    static func configureSession(offMain: Bool = true) {
        let apply: @Sendable () -> Void = {
            try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [])
            try? AVAudioSession.sharedInstance().setActive(true)
        }
        if offMain { DispatchQueue.global(qos: .userInitiated).async(execute: apply) } else { apply() }
    }

    func play(_ event: SoundEvent, volume: Float) {
        guard enabled else { return }
        playCount += 1
        guard event != .ambient, let url = SoundCatalog.url(for: event) else { return }
        let player: AVAudioPlayer
        if let cached = players[event] { player = cached } else {
            guard let p = try? AVAudioPlayer(contentsOf: url) else { return }
            p.enableRate = true; p.prepareToPlay(); players[event] = p; player = p
        }
        let j = Self.jitter(seed: UInt64(truncatingIfNeeded: playCount))
        player.volume = min(1, SoundCatalog.volume(for: event, master: master) * j.volumeScale * min(max(volume, 0), 1))
        player.rate = j.rate
        player.currentTime = 0
        player.play()
        if SoundCatalog.specs[event]?.ducksAmbient == true, ambient != nil {
            setDuck(.thunder, true)
            unduck?.cancel()
            let item = DispatchWorkItem { [weak self] in self?.unduck = nil; self?.setDuck(.thunder, false) }
            unduck = item
            DispatchQueue.main.asyncAfter(deadline: .now() + player.duration / Double(max(player.rate, 0.5)), execute: item)
        }
    }

    func startAmbient() {
        guard enabled, ambient?.isPlaying != true, let url = SoundCatalog.url(for: .ambient), let p = try? AVAudioPlayer(contentsOf: url) else { return }
        p.numberOfLoops = -1
        p.volume = duck.ducked ? Self.duckedVolume : SoundCatalog.ambientVolume
        p.play()
        ambient = p
    }

    func stopAmbient() { ambient?.stop(); ambient = nil; cancelThunderDuck() }

    /// Lowers the garden bed while a clue is read aloud, then brings it back (unless the thunder roll still plays).
    func duckAmbient(_ on: Bool) {
        setDuck(.readAloud, on)
        WeatherSoundPlayer.shared.setReadAloud(on)
    }

    /// Lowers the garden bed while a weather bed plays.
    func duckForWeather(_ on: Bool) { setDuck(.weather, on) }

    static let duckedVolume: Float = 0.08

    private func setDuck(_ reason: DuckState.Reason, _ on: Bool) {
        guard let change = duck.set(reason, on) else { return }
        ambient?.setVolume(change ? Self.duckedVolume : SoundCatalog.ambientVolume, fadeDuration: change ? 0.25 : 0.6)
    }

    private func cancelThunderDuck() {
        unduck?.cancel(); unduck = nil
        _ = duck.set(.thunder, false)
    }
}

//
//  GrassAmbientAudio.swift
//
//  Soft ambient bed for the grass slide. Plays while the notch is expanded:
//  fades in over 1.5s on open, loops forever, and at each loop boundary fades
//  out then back in so the seam never hard-cuts. Collapsing fades out and
//  stops.
//

import AVFoundation
import Foundation

@MainActor
final class GrassAmbientAudio {

    private static let resourceName = "grass-fields"
    private static let resourceExt = "mp3"
    private static let fadeDuration: TimeInterval = 1.5
    /// Quiet enough to sit under the UI without jump-scaring on open.
    private static let peakVolume: Float = 0.45
    private static let fadeTick: TimeInterval = 1.0 / 30.0

    private var player: AVAudioPlayer?
    private var fadeTimer: Timer?
    private var loopWatchTimer: Timer?

    /// True while a close/stop fade is in flight — suppresses loop handling.
    private var stopping = false
    /// True while we're in the end-of-loop fade-out → seek → fade-in sequence.
    private var looping = false

    // MARK: - Public

    func start() {
        stopping = false
        looping = false
        cancelTimers()

        guard let player = ensurePlayer() else { return }
        player.currentTime = 0
        player.volume = 0
        player.numberOfLoops = 0   // we loop manually so we can fade the seam
        player.play()
        fade(to: Self.peakVolume, duration: Self.fadeDuration)
        startLoopWatch()
    }

    func stop() {
        stopping = true
        looping = false
        cancelLoopWatch()

        guard let player, player.isPlaying || player.volume > 0 else {
            hardStop()
            return
        }
        fade(to: 0, duration: Self.fadeDuration) { [weak self] in
            self?.hardStop()
        }
    }

    // MARK: - Player

    private func ensurePlayer() -> AVAudioPlayer? {
        if let player { return player }
        guard let url = Bundle.main.url(
            forResource: Self.resourceName,
            withExtension: Self.resourceExt
        ) else {
            print("GrassAmbientAudio: missing \(Self.resourceName).\(Self.resourceExt) in bundle")
            return nil
        }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.prepareToPlay()
            self.player = player
            return player
        } catch {
            print("GrassAmbientAudio: failed to load — \(error)")
            return nil
        }
    }

    private func hardStop() {
        cancelTimers()
        player?.stop()
        player?.currentTime = 0
        player?.volume = 0
        stopping = false
        looping = false
    }

    // MARK: - Loop seam (fade out → seek → fade in)

    private func startLoopWatch() {
        cancelLoopWatch()
        // Poll currentTime; AVAudioPlayer has no "approaching end" callback.
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkLoopSeam() }
        }
        RunLoop.main.add(timer, forMode: .common)
        loopWatchTimer = timer
    }

    private func cancelLoopWatch() {
        loopWatchTimer?.invalidate()
        loopWatchTimer = nil
    }

    private func checkLoopSeam() {
        guard !stopping, !looping, let player, player.isPlaying else { return }
        let remaining = player.duration - player.currentTime
        guard remaining <= Self.fadeDuration, remaining >= 0 else { return }

        looping = true
        fade(to: 0, duration: max(remaining, 0.05)) { [weak self] in
            guard let self, !self.stopping else { return }
            player.currentTime = 0
            if !player.isPlaying { player.play() }
            self.fade(to: Self.peakVolume, duration: Self.fadeDuration) {
                self.looping = false
            }
        }
    }

    // MARK: - Volume ramp

    private func fade(
        to target: Float,
        duration: TimeInterval,
        completion: (() -> Void)? = nil
    ) {
        fadeTimer?.invalidate()
        guard let player else {
            completion?()
            return
        }

        let start = player.volume
        if duration <= 0 || abs(start - target) < 0.001 {
            player.volume = target
            completion?()
            return
        }

        let steps = max(1, Int((duration / Self.fadeTick).rounded()))
        var step = 0
        let timer = Timer(timeInterval: Self.fadeTick, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self else {
                    timer.invalidate()
                    return
                }
                step += 1
                let t = min(1, Float(step) / Float(steps))
                // Smoothstep — ease in/out so the bed doesn't feel linear/mechanical.
                let s = t * t * (3 - 2 * t)
                player.volume = start + (target - start) * s
                if step >= steps {
                    timer.invalidate()
                    if self.fadeTimer === timer { self.fadeTimer = nil }
                    player.volume = target
                    completion?()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        fadeTimer = timer
    }

    private func cancelTimers() {
        fadeTimer?.invalidate()
        fadeTimer = nil
        cancelLoopWatch()
    }
}

import AVFoundation

/// A drum roll that ends in a fanfare when the winner is revealed on the TV.
@MainActor
final class WinnerSound {
    /// When the drum roll ends. Must match `Tools/winner_sound.py`.
    private static let revealTime = 3.2

    private var player: AVPlayer?
    private var spectrum: AudioSpectrum?
    private var observer: Any?
    private var fallback: Task<Void, Never>?
    private var onReveal: (() -> Void)?

    /// Calls `onReveal` when the end of the drum roll is heard, also when AirPlay delays the sound.
    func play(onReveal: @escaping () -> Void) {
        stop()
        self.onReveal = onReveal
        // The winner must be shown even if the sound never starts.
        fallback = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { self?.reveal() }
        }
        guard let url = Bundle.main.url(forResource: "winner", withExtension: "m4a") else { return }
        let item = AVPlayerItem(url: url), player = AVPlayer(playerItem: item), spectrum = AudioSpectrum()
        (self.player, self.spectrum) = (player, spectrum)
        observer = player.addBoundaryTimeObserver(
            forTimes: [NSValue(time: CMTime(seconds: Self.revealTime, preferredTimescale: 600))], queue: .main
        ) { [weak self] in
            MainActor.assumeIsolated { self?.reveal() }
        }
        Task {
            await spectrum.attach(to: item)
            guard self.player === player else { return }
            try? AVAudioSession.sharedInstance().setActive(true)
            player.play()
        }
    }

    func stop() {
        fallback?.cancel()
        if let observer { player?.removeTimeObserver(observer) }
        player?.pause()
        (player, spectrum, observer, fallback, onReveal) = (nil, nil, nil, nil, nil)
    }

    /// How loud each frequency band is right now, for the visualizer.
    func levels() -> [Float]? {
        guard let player, player.timeControlStatus == .playing else { return nil }
        return spectrum?.levels(at: player.currentTime().seconds)
    }

    private func reveal() {
        fallback?.cancel()
        onReveal?()
        onReveal = nil
    }
}

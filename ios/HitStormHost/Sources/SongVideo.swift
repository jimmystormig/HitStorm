import AVFoundation

/// The music video, without sound, kept in step with the song that is playing.
@MainActor
final class SongVideo {
    let player: AVPlayer
    private let audio: AVPlayer
    private var following: Task<Void, Never>?

    /// Starts loading, so that the video is ready when it is needed.
    init(url: URL, audio: AVPlayer) {
        self.audio = audio
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 5
        player = AVPlayer(playerItem: item)
        player.isMuted = true
        // Otherwise AirPlay would take over the whole TV with just the video.
        player.allowsExternalPlayback = false
        // Lets the video start at an exact time.
        player.automaticallyWaitsToMinimizeStalling = false
    }

    /// Calls `onReady` once the video is running.
    func start(onReady: @escaping () -> Void) {
        guard following == nil else { return }
        let requestedAt = Date()
        following = Task { [weak self] in
            var isReady = false
            while !Task.isCancelled {
                guard let self else { return }
                if let error = self.player.currentItem?.error { return print("[video] failed: \(error)") }
                if await self.follow(), !isReady {
                    isReady = true
                    print(String(format: "[video] shown %.1f s after the answer", Date().timeIntervalSince(requestedAt)))
                    onReady()
                }
                try? await Task.sleep(for: .milliseconds(isReady ? 500 : 100))
            }
        }
    }

    func stop() {
        following?.cancel()
        player.pause()
    }

    /// Pauses with the song and corrects the video if it has drifted. Returns whether it is running.
    private func follow() async -> Bool {
        guard player.currentItem?.status == .readyToPlay else { return false }
        guard audio.timeControlStatus == .playing else {
            player.pause()
            return false
        }
        let drift = player.currentTime().seconds - audio.currentTime().seconds
        if player.rate == 0 || abs(drift) > 0.15 {
            // Aim a little ahead, since it takes a moment to get there.
            let target = audio.currentTime() + CMTime(seconds: 0.6, preferredTimescale: 600)
            guard await player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero), !Task.isCancelled else { return false }
            let now = CMClockGetTime(CMClockGetHostTimeClock())
            player.setRate(1, time: target, atHostTime: now + (target - audio.currentTime()))
            print(String(format: "[video] started, was %.2f s off", drift))
            // It stands still at the target until then, which would look like drift.
            try? await Task.sleep(for: .milliseconds(700))
        }
        return player.rate > 0
    }
}

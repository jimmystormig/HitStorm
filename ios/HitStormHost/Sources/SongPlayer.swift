import AVFoundation
import Combine
import MediaPlayer

/// Plays random songs from a playlist, keeping the next one buffered while the current one plays.
@MainActor
final class SongPlayer {
    enum Phase: String, Encodable {
        case idle, loading, playing, paused, ended, failed
    }

    private(set) var phase: Phase = .idle {
        didSet {
            guard phase != oldValue else { return }
            updateNowPlaying()
            onChange?()
        }
    }
    private(set) var current: Song?
    private(set) var problem: String?

    /// The visualizer and the video are only used, and only loaded, for a TV.
    var isOnTV = false {
        didSet {
            guard isOnTV != oldValue else { return }
            if isOnTV {
                Task { await prepareForTV() }
            } else {
                leaveTV()
                upcomingVideo = nil
            }
        }
    }
    /// The video, once it is running.
    private(set) var shownVideo: SongVideo? { didSet { if shownVideo !== oldValue { onChange?() } } }
    private var video: SongVideo?
    private var videoURL: URL?
    /// The next song, once it is buffered, and its video. Videos can take many seconds to load.
    private var upcomingSong: PreparedSong?
    private var upcomingVideo: SongVideo?
    private var spectrum: AudioSpectrum?

    var onChange: (() -> Void)?
    var onOutOfSongs: (() -> Void)?

    /// Years that the next song shouldn't be from, if possible.
    var yearsToAvoid: (() -> Set<Int>)?

    private var queue = SongQueue()
    /// The songs that the next one is being picked from.
    private var candidates: [Song] = []
    private var upcoming: Task<PreparedSong, Error>?
    private var starting: Task<Void, Never>?
    private var player = AVPlayer()
    private var subscriptions = Set<AnyCancellable>()
    private var songNumber = 0
    private var requestedAt: Date?

    init() {
        // Set before any song is buffered, so that its player gets the right audio route.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
        setUpRemoteControls()
    }

    /// Stops the music and starts over with these songs in random order.
    func load(_ songs: [Song]) {
        stop()
        upcoming?.cancel()
        (upcoming, upcomingSong, upcomingVideo) = (nil, nil, nil)
        songNumber = 0
        queue = SongQueue(songs)
        candidates = []
        // Wait a little, so that browsing the playlists doesn't send a request to YouTube for each one.
        prepareUpcoming(after: .seconds(1))
    }

    /// Takes songs that won't be played, preferably from other years than `years`, the current song and the next one.
    func draw(_ count: Int, avoiding years: Set<Int> = []) -> [Song]? {
        guard queue.count >= count + SongLoader.maxCandidates else { return nil }
        let years = years.union((candidates + [current, upcomingSong?.song].compactMap { $0 }).map(\.year))
        return (0..<count).compactMap { _ in queue.draw(avoiding: years, except: candidates) }
    }

    func playNext() {
        stop()
        if upcoming == nil { prepareUpcoming() }
        guard let upcoming else { onOutOfSongs?(); return }
        problem = nil
        requestedAt = Date()
        phase = .loading
        starting = Task {
            do {
                let prepared = try await upcoming.value
                guard !Task.isCancelled else { return }
                try AVAudioSession.sharedInstance().setActive(true)
                songNumber += 1
                current = prepared.song
                player = prepared.player
                videoURL = prepared.videoURL
                video = upcomingVideo
                (upcomingSong, upcomingVideo) = (nil, nil)
                if isOnTV { await prepareForTV() }
                guard !Task.isCancelled else { return }
                observePlayer()
                player.play()
                prepareUpcoming()
            } catch {
                if !Task.isCancelled { fail(error) }
            }
        }
    }

    func togglePlayback() {
        guard current != nil, phase != .failed else { return }
        if phase == .ended { player.seek(to: .zero) }
        player.timeControlStatus == .paused ? player.play() : player.pause()
    }

    func stop() {
        starting?.cancel()
        subscriptions = []
        player.pause()
        leaveTV()
        videoURL = nil
        current = nil
        phase = .idle
    }

    // MARK: - TV

    private func loadUpcomingVideo() {
        guard isOnTV, upcomingVideo == nil, let upcomingSong, let url = upcomingSong.videoURL else { return }
        upcomingVideo = SongVideo(url: url, audio: upcomingSong.player)
    }

    private func prepareForTV() async {
        loadUpcomingVideo()
        guard current != nil, let item = player.currentItem else { return }
        if video == nil, let videoURL { video = SongVideo(url: videoURL, audio: player) }
        if spectrum == nil {
            let spectrum = AudioSpectrum()
            self.spectrum = spectrum
            await spectrum.attach(to: item)
        }
    }

    private func leaveTV() {
        video?.stop()
        (video, shownVideo, spectrum) = (nil, nil, nil)
        player.currentItem?.audioMix = nil
    }

    /// Shows the video, if there is one, as soon as it runs in step with the song.
    func showVideo() {
        guard let video else { return }
        video.start { [weak self] in if self?.video === video { self?.shownVideo = video } }
    }

    /// How loud each frequency band is right now, or `nil` when nothing is heard.
    func levels() -> [Float]? {
        phase == .playing ? spectrum?.levels(at: player.currentTime().seconds) : nil
    }

    private func prepareUpcoming(after delay: Duration = .zero) {
        // The current song may end up on the same timeline.
        let years = (yearsToAvoid?() ?? []).union([current?.year].compactMap { $0 })
        let candidates = queue.next(SongLoader.maxCandidates, avoiding: years)
        self.candidates = candidates
        guard !candidates.isEmpty else { upcoming = nil; return }
        upcoming = Task {
            do {
                try await Task.sleep(for: delay)
                let prepared = try await SongLoader.prepareFirst(of: candidates)
                try Task.checkCancellation()
                // Also removes the songs before it, which failed.
                queue.remove(candidates.prefix { $0 != prepared.song } + [prepared.song])
                self.candidates = []
                upcomingSong = prepared
                loadUpcomingVideo()
                return prepared
            } catch {
                if !Task.isCancelled {
                    // Forget these songs, so that the next attempt uses others.
                    queue.remove(candidates)
                    self.candidates = []
                    upcoming = nil
                }
                throw error
            }
        }
    }

    private func fail(_ error: Error) {
        player.pause()
        problem = String(localized: "Couldn't load a song: \(error.localizedDescription)")
        phase = .failed
    }

    private func observePlayer() {
        subscriptions = []
        player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self, self.current != nil, self.phase != .failed else { return }
                switch status {
                case .playing:
                    self.phase = .playing
                    if let requestedAt = self.requestedAt {
                        print(String(format: "[start] song %d after %.2f s", self.songNumber, Date().timeIntervalSince(requestedAt)))
                        self.requestedAt = nil
                    }
                // The player also reports `paused` for a moment while a new song is starting.
                case .paused: if self.phase == .playing { self.phase = .paused }
                default: break
                }
            }
            .store(in: &subscriptions)
        player.publisher(for: \.currentItem?.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self, status == .failed, let error = self.player.currentItem?.error else { return }
                self.fail(error)
            }
            .store(in: &subscriptions)
        NotificationCenter.default
            .publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: player.currentItem)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.phase = .ended }
            .store(in: &subscriptions)
    }

    private func setUpRemoteControls() {
        let commands = MPRemoteCommandCenter.shared()
        commands.playCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { if self?.current != nil { self?.player.play() } }
            return .success
        }
        commands.pauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.player.pause() }
            return .success
        }
    }

    /// Lock screen, Control Center and AirPlay receivers show this, so it must not give the song away.
    private func updateNowPlaying() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = current == nil ? nil : [
            MPMediaItemPropertyTitle: String(localized: "Song \(songNumber)"),
            MPMediaItemPropertyArtist: "HitStorm",
            MPNowPlayingInfoPropertyPlaybackRate: phase == .playing ? 1.0 : 0.0,
        ]
    }
}

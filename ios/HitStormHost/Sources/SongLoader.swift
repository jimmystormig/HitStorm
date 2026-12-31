import AVFoundation
import YouTubeKit

/// A song that is buffered in its own paused player, so that it starts as soon as it is needed.
struct PreparedSong {
    let song: Song
    let player: AVPlayer
    let videoURL: URL?
}

struct SongLoadError: LocalizedError {
    let errorDescription: String?
}

/// Finds YouTube audio links on the device. No server is involved.
enum SongLoader {
    static let maxCandidates = 3

    /// Tries songs from `candidates` in order until one works. Capped, so that a
    /// rate-limited network doesn't get hammered with more requests.
    static func prepareFirst(of candidates: [Song]) async throws -> PreparedSong {
        var lastError: Error = SongLoadError(errorDescription: String(localized: "No songs left"))
        for song in candidates.prefix(maxCandidates) {
            for attempt in 0..<2 {
                try Task.checkCancellation()
                do {
                    return try await prepare(song)
                } catch {
                    print("[loader] \(song.videoId) attempt \(attempt + 1) failed: \(error)")
                    lastError = error
                    try await Task.sleep(for: .seconds(1))
                }
            }
        }
        throw lastError
    }

    private static func prepare(_ song: Song) async throws -> PreparedSong {
        let streams = try await YouTube(videoID: song.videoId, methods: [.local]).streams
        guard let stream = streams.filterAudioOnly()
            .filter({ $0.fileExtension == .m4a && $0.isNativelyPlayable })
            .highestAudioBitrateStream()
        else { throw SongLoadError(errorDescription: String(localized: "No playable audio")) }
        try await stream.waitUntilAvailable()
        let video = streams.filterVideoOnly()
            .filter { $0.fileExtension == .mp4 && $0.isNativelyPlayable && ($0.videoResolution ?? 0) <= 1080 }
            .highestResolutionStream()
        return PreparedSong(song: song, player: try await buffer(stream.url), videoURL: video?.url)
    }

    @MainActor
    private static func buffer(_ url: URL) async throws -> AVPlayer {
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        let deadline = Date().addingTimeInterval(15)
        while !(item.status == .readyToPlay && item.isPlaybackLikelyToKeepUp) {
            if item.status == .failed {
                throw item.error ?? SongLoadError(errorDescription: String(localized: "The audio couldn't be opened"))
            }
            if Date() > deadline {
                // Slow network: a song that has opened can still finish buffering while it plays.
                if item.status == .readyToPlay { break }
                throw SongLoadError(errorDescription: String(localized: "The audio took too long to load"))
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        return player
    }
}

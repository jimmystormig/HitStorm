import AVFoundation
import Foundation
import YouTubeKit

struct Playlist: Decodable { let id: String; let songs: [Song] }
struct Song: Decodable { let title: String; let artist: String; let videoId: String }

struct ProbeError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// Fetches one byte range and returns the file's total size.
func fetchRange(_ url: URL, from start: Int, length: Int) async throws -> Int {
    var request = URLRequest(url: url, timeoutInterval: 15)
    request.setValue("bytes=\(start)-\(start + length - 1)", forHTTPHeaderField: "Range")
    let (data, response) = try await URLSession.shared.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw ProbeError("no HTTP response") }
    guard http.statusCode == 206, !data.isEmpty else { throw ProbeError("HTTP \(http.statusCode) at byte \(start)") }
    guard let total = http.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last.flatMap({ Int($0) })
    else { throw ProbeError("no total size") }
    return total
}

/// Plays muted, then seeks past the middle, checking that the clock advances both times.
@MainActor
func checkPlayback(_ url: URL) async throws {
    let item = AVPlayerItem(url: url)
    let player = AVPlayer(playerItem: item)
    player.isMuted = true
    defer { player.pause() }

    func waitFor(_ seconds: Double) async throws {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if item.status == .failed { throw ProbeError("AVPlayer: \(item.error?.localizedDescription ?? "failed")") }
            if player.currentTime().seconds >= seconds { return }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        throw ProbeError("AVPlayer stalled at \(player.currentTime().seconds)s")
    }

    player.play()
    try await waitFor(2)
    let middle = try await item.asset.load(.duration).seconds * 0.6
    await player.seek(to: CMTime(seconds: middle, preferredTimescale: 600))
    try await waitFor(middle + 2)
}

setvbuf(stdout, nil, _IOLBF, 0)
var arguments = Array(CommandLine.arguments.dropFirst())
func option(_ name: String, default value: Int) -> Int {
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count,
          let number = Int(arguments[index + 1]), number >= 0 else { return value }
    arguments.removeSubrange(index...(index + 1))
    return number
}
let every = max(1, option("--every", default: 1))
let offset = option("--offset", default: 0) % every
var playsLeft = option("--play", default: 0)
guard let path = arguments.first else {
    print("usage: YouTubeKitProbe <playlist.json> [--every N] [--offset N] [--play N]")
    exit(2)
}

let playlist = try JSONDecoder().decode(Playlist.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
let songs = playlist.songs.enumerated().filter { $0.offset % every == offset }.map(\.element)
var passed = 0
var played = 0
var times: [Double] = []

for song in songs {
    let start = Date()
    var step = "extract"
    do {
        let streams = try await YouTube(videoID: song.videoId, methods: [.local]).streams
        guard let stream = streams.filterAudioOnly().filter({ $0.fileExtension == .m4a && $0.isNativelyPlayable })
            .highestAudioBitrateStream() else { throw ProbeError("no playable m4a audio (\(streams.count) streams)") }
        let extracted = Date().timeIntervalSince(start)
        step = "wait"
        try await stream.waitUntilAvailable()
        let ready = Date().timeIntervalSince(start)
        step = "fetch"
        // The end is checked too, since YouTube can serve the start and then refuse the rest.
        let size = try await fetchRange(stream.url, from: 0, length: 65_536)
        _ = try await fetchRange(stream.url, from: max(0, size - 65_536), length: 65_536)
        var note = ""
        if playsLeft > 0 {
            playsLeft -= 1
            step = "play"
            try await checkPlayback(stream.url)
            played += 1
            note = " played+seeked"
        }
        passed += 1
        times.append(ready)
        print(String(format: "OK   %@ extract %.1fs ready %.1fs%@  %@", song.videoId, extracted, ready, note, song.title))
    } catch {
        print("FAIL \(song.videoId) [\(step)] \(error)  \(song.title)")
    }
}

times.sort()
let median = times.isEmpty ? 0 : times[times.count / 2]
print(String(format: "SUMMARY %@: %d/%d ok, %d played, median ready %.1fs, slowest %.1fs",
             playlist.id, passed, songs.count, played, median, times.last ?? 0))
exit(passed == songs.count ? 0 : 1)

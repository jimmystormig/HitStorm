import Foundation

struct Song: Decodable, Equatable {
    let title: String
    let artist: String
    let year: Int
    let videoId: String
    var wrongArtists: [String]?
    var wrongTitles: [String]?

    var card: Card { Card(title: title, artist: artist, year: year) }
}

extension Song {
    /// The right artist and title among wrong ones, in random order.
    func choices(from playlist: [Song]) -> Game.Choices {
        Game.Choices(artists: Self.mix(artist, wrongArtists ?? [], playlist.map(\.artist)),
                     titles: Self.mix(title, wrongTitles ?? [], playlist.map(\.title)))
    }

    /// Prefers the wrong answers that were picked for the song, and fills up with others from the playlist.
    private static func mix(_ answer: String, _ picked: [String], _ others: [String]) -> [String] {
        var seen: Set = [answer.lowercased()]
        let wrong = (picked + others.shuffled()).filter { seen.insert($0.lowercased()).inserted }
        return ([answer] + wrong.prefix(2)).shuffled()
    }
}

struct Playlist: Decodable, Identifiable {
    let id: String
    let name: String
    let songs: [Song]
}

enum SongLibrary {
    /// The bundled playlists, with one that combines them all first.
    static let playlists: [Playlist] = {
        let files = Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? []
        let playlists = files
            .compactMap { try? JSONDecoder().decode(Playlist.self, from: Data(contentsOf: $0)) }
            .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        // The same song can be in several playlists, sometimes with different videos.
        var seen = Set<String>()
        let all = playlists.flatMap(\.songs).filter { seen.insert("\($0.title)|\($0.artist)".lowercased()).inserted }
        return [Playlist(id: "all", name: String(localized: "All playlists"), songs: all)] + playlists
    }()
}

/// The songs left to play, in random order. A year comes up as often as it has songs in the playlist.
struct SongQueue {
    private var songs: [Song]

    init(_ songs: [Song] = []) { self.songs = songs.shuffled() }

    var count: Int { songs.count }

    /// The next songs that aren't from `years`, followed by those that are, in case there are too few others.
    func next(_ count: Int, avoiding years: Set<Int> = []) -> [Song] {
        let others = songs.filter { !years.contains($0.year) }
        return Array((others + songs.filter { years.contains($0.year) }).prefix(count))
    }

    /// Takes the next song.
    mutating func draw(avoiding years: Set<Int> = [], except excluded: [Song] = []) -> Song? {
        guard let song = next(excluded.count + 1, avoiding: years).first(where: { !excluded.contains($0) }) else { return nil }
        remove([song])
        return song
    }

    mutating func remove(_ unwanted: [Song]) { songs.removeAll(where: unwanted.contains) }
}

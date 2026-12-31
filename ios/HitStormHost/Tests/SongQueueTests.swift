import XCTest

final class SongQueueTests: XCTestCase {
    private func songs(_ years: ClosedRange<Int>, perYear: Int) -> [Song] {
        years.flatMap { year in (0..<perYear).map { Song(title: "\(year)-\($0)", artist: "Artist", year: year, videoId: "\(year)-\($0)") } }
    }

    func testYearsComeUpAsOftenAsTheyHaveSongs() {
        // 2000 has four times as many songs, so it should come first four times out of five.
        let songs = songs(1990...1990, perYear: 10) + songs(2000...2000, perYear: 40)
        let count = (0..<5000).filter { _ in SongQueue(songs).next(1)[0].year == 2000 }.count
        XCTAssertEqual(Double(count) / 5000, 0.8, accuracy: 0.05)
    }

    func testAvoidedYearsComeLast() {
        var queue = SongQueue(songs(1990...1992, perYear: 2))
        let years = (0..<6).compactMap { _ in queue.draw(avoiding: [1990, 1991])?.year }
        XCTAssertEqual(years.prefix(2), [1992, 1992])
        XCTAssertEqual(years.count, 6, "avoided years are still better than nothing")
    }

    func testExcludedSongsAreNotDrawn() {
        var queue = SongQueue(songs(1990...1994, perYear: 1))
        let excluded = queue.next(3)
        let drawn = (0..<3).map { _ in queue.draw(except: excluded) }
        XCTAssertEqual(drawn.compactMap { $0 }.count, 2)
        XCTAssertTrue(drawn.allSatisfy { $0.map { !excluded.contains($0) } ?? true })
        XCTAssertEqual(queue.count, 3)
    }

    func testNoPlayerGetsTwoSongsFromTheSameYearInALongGame() {
        var queue = SongQueue(songs(1950...2025, perYear: 5))
        var timelines = (0..<8).map { _ in [queue.draw()!.year] }
        for turn in 0..<(8 * 20) {
            // The app avoids the years of two players, since a swap gives the next song to the current one.
            let years = Set(timelines[turn % 8] + timelines[(turn + 1) % 8])
            timelines[turn % 8].append(queue.draw(avoiding: years)!.year)
        }
        for timeline in timelines { XCTAssertEqual(Set(timeline).count, timeline.count) }
    }
}

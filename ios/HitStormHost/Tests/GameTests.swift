import XCTest

final class GameTests: XCTestCase {
    private func card(_ year: Int) -> Card { Card(title: "Song \(year)", artist: "Artist", year: year) }

    private func game(_ names: String..., target: Int = 5) -> Game {
        Game(players: names.map { ($0, $0) }, startingCards: names.map { _ in card(1990) }, target: target)
    }

    /// Plays one turn for whoever is up. A song from 2000 after the last card is right as long as all are from 2000 or before.
    private func play(_ game: inout Game, correct: Bool) {
        let player = game.currentPlayer
        XCTAssertEqual(game.place(card(2000), at: correct ? player.cards.count : 0, by: player.id)?.correct, correct)
        game.advance()
    }

    func testEveryoneStartsWithOneCard() {
        XCTAssertEqual(game("A", "B").players.map(\.cards.count), [1, 1])
    }

    func testPlacementAtEveryPosition() {
        for (year, right) in [(1980, [0]), (1990, [0, 1]), (1995, [1]), (2000, [1, 2]), (2010, [2])] {
            for position in 0...2 {
                var game = game("A")
                play(&game, correct: true) // timeline: 1990, 2000
                let result = game.place(card(year), at: position, by: "A")
                XCTAssertEqual(result?.correct, right.contains(position), "\(year) at \(position)")
                XCTAssertEqual(game.players[0].cards.count, right.contains(position) ? 3 : 2)
                XCTAssertEqual(game.players[0].cards.map(\.year), game.players[0].cards.map(\.year).sorted())
            }
        }
    }

    func testRemembersTheYearsOfLostCards() {
        var game = game("A", "B")
        play(&game, correct: false)
        XCTAssertEqual(game.players.map(\.years), [[1990, 2000], [1990]])
    }

    func testRejectsInvalidPlacements() {
        var game = game("A", "B")
        XCTAssertNil(game.place(card(2000), at: 1, by: "B"), "not B's turn")
        XCTAssertNil(game.place(card(2000), at: 2, by: "A"), "outside the timeline")
        XCTAssertNil(game.place(card(2000), at: -1, by: "A"), "outside the timeline")
        XCTAssertNotNil(game.place(card(2000), at: 1, by: "A"))
        XCTAssertNil(game.place(card(2000), at: 1, by: "A"), "already placed")
        XCTAssertEqual(game.players[0].cards.count, 2)
    }

    func testTurnsGoRound() {
        var game = game("A", "B", "C")
        var order: [String] = []
        for _ in 0..<5 { order.append(game.currentPlayer.id); play(&game, correct: false) }
        XCTAssertEqual(order, ["A", "B", "C", "A", "B"])
        XCTAssertEqual(game.turn, 6)
    }

    func testRoundIsFinishedBeforeSomeoneWins() {
        var game = game("A", "B", target: 3)
        play(&game, correct: true); play(&game, correct: false)
        XCTAssertFalse(game.isLastRound)
        play(&game, correct: true) // A reaches 3
        XCTAssertEqual(game.stage, .placing)
        XCTAssertTrue(game.isLastRound)
        XCTAssertEqual(game.currentPlayer.id, "B")
        play(&game, correct: true)
        XCTAssertEqual(game.stage, .finished(winners: ["A"]))
    }

    func testTiePlaysOnUntilOneLeads() {
        var game = game("A", "B", target: 2)
        play(&game, correct: true); play(&game, correct: true)
        XCTAssertEqual(game.stage, .placing)
        XCTAssertTrue(game.isTiebreak)
        XCTAssertFalse(game.isLastRound)
        play(&game, correct: false); play(&game, correct: false)
        XCTAssertEqual(game.stage, .placing, "still tied")
        play(&game, correct: false); play(&game, correct: true)
        XCTAssertEqual(game.stage, .finished(winners: ["B"]))
    }

    func testSkippingKeepsCardsAndCountsAsATurn() {
        var game = game("A", "B")
        game.advance()
        XCTAssertEqual(game.currentPlayer.id, "B")
        XCTAssertEqual(game.players.map(\.cards.count), [1, 1])
    }

    func testEndingEarlyNamesEveryLeader() {
        var game = game("A", "B", "C")
        play(&game, correct: true); play(&game, correct: true)
        game.finish()
        XCTAssertEqual(game.stage, .finished(winners: ["A", "B"]))
        game.advance()
        XCTAssertEqual(game.stage, .finished(winners: ["A", "B"]), "a finished game stays finished")
        XCTAssertNil(game.place(card(2000), at: 0, by: "C"))
    }

    // MARK: - Pro

    private let choices = Game.Choices(artists: ["Artist", "Other"], titles: ["Song 2000", "Other"])

    private func proGame(tokens: Int = 0, target: Int = 15) -> Game {
        var game = Game(players: [("A", "A")], startingCards: [card(1990)], target: target, isPro: true)
        for _ in 0..<tokens { playPro(&game, artist: "Artist", title: "Song 2000") }
        return game
    }

    @discardableResult
    private func playPro(_ game: inout Game, artist: String?, title: String?) -> Game.Naming? {
        let last = game.currentPlayer.cards.count
        XCTAssertEqual(game.place(card(2000), at: last, by: "A", choices: choices)?.correct, true)
        let naming = game.name(artist: artist, title: title, by: "A")
        game.advance()
        return naming
    }

    func testBothArtistAndTitleEarnAToken() {
        for (artist, title, token) in [("Artist", "Song 2000", true), ("Artist", "Other", false),
                                       ("Other", "Song 2000", false), (nil, nil, false)] as [(String?, String?, Bool)] {
            var game = proGame()
            XCTAssertEqual(playPro(&game, artist: artist, title: title)?.earnedToken, token)
            XCTAssertEqual(game.players[0].tokens, token ? 1 : 0)
            XCTAssertEqual(game.players[0].cards.count, 2, "the card is kept either way")
        }
    }

    func testCardStaysHiddenWhileNaming() {
        var game = proGame()
        _ = game.place(card(2000), at: 1, by: "A", choices: choices)
        XCTAssertEqual(game.players[0].cards.count, 1)
        game.advance()
        XCTAssertEqual(game.turn, 1, "can't move on before the answer")
        XCTAssertNil(game.name(artist: "Artist", title: "Song 2000", by: "B"))
        XCTAssertNotNil(game.name(artist: "Artist", title: "Song 2000", by: "A"))
        XCTAssertNil(game.name(artist: "Artist", title: "Song 2000", by: "A"), "only one answer")
        XCTAssertEqual(game.players[0].tokens, 1)
    }

    func testWrongPlacementSkipsNaming() {
        var game = proGame()
        let placement = game.place(card(2000), at: 0, by: "A", choices: choices)
        XCTAssertEqual(game.stage, .result(placement!))
    }

    func testTokensAreCapped() {
        XCTAssertEqual(proGame(tokens: 7).players[0].tokens, 5)
    }

    func testSwappingCostsAToken() {
        var game = proGame()
        XCTAssertFalse(game.swapSong(by: "A"), "no tokens")
        game = proGame(tokens: 1)
        let turn = game.turn
        XCTAssertFalse(game.swapSong(by: "B"))
        XCTAssertTrue(game.swapSong(by: "A"))
        XCTAssertEqual(game.players[0].tokens, 0)
        XCTAssertEqual(game.turn, turn, "still the same turn")
    }

    func testBuyingACardPutsItInTheRightPlace() {
        for year in [1980, 1990, 1995, 2000, 2010] {
            var game = proGame(tokens: 3)
            XCTAssertTrue(game.buy(card(year), by: "A"))
            XCTAssertEqual(game.players[0].tokens, 0)
            XCTAssertEqual(game.players[0].cards.map(\.year), ([1990, 2000, 2000, 2000] + [year]).sorted())
            XCTAssertEqual(game.stage, .placing, "the turn continues")
            XCTAssertFalse(game.buy(card(year), by: "A"), "not enough tokens left")
        }
    }

    func testEndingWhileNamingCountsTheCard() {
        var game = proGame()
        _ = game.place(card(2000), at: 1, by: "A", choices: choices)
        game.finish()
        XCTAssertEqual(game.players[0].cards.count, 2)
        XCTAssertEqual(game.stage, .finished(winners: ["A"]))
    }

    func testClassicHasNoNamingOrTokens() {
        var game = game("A")
        let placement = game.place(card(2000), at: 1, by: "A", choices: choices)
        XCTAssertEqual(game.stage, .result(placement!))
        XCTAssertFalse(game.canSpend(0, by: "A"))
    }

    func testPlayingAlone() {
        var game = game("A", target: 2)
        play(&game, correct: true)
        XCTAssertEqual(game.stage, .finished(winners: ["A"]))
    }
}

/// A song as it appears on a timeline.
struct Card: Codable, Equatable {
    let title: String
    let artist: String
    let year: Int
}

/// The rules. Knows nothing about audio, screens or the network.
///
/// - Everyone starts with one card, which counts towards the target.
/// - Players take turns placing a song on their own timeline. A wrong placement loses the card.
/// - When someone reaches the target the round is finished first, so that everyone gets equally many turns.
/// - If the lead is shared at that point, everyone plays another round.
///
/// Pro mode adds tokens. After a right placement the player picks the artist and title from a few choices,
/// and earns a token by getting both right. Before placing, a token can be spent to swap the song, and
/// three to get a card for free.
struct Game {
    struct Player: Identifiable, Equatable {
        let id: String
        let name: String
        /// Sorted by year.
        fileprivate(set) var cards: [Card]
        fileprivate(set) var tokens = 0
        /// The years of all the songs they have been given, including the ones they lost.
        fileprivate(set) var years: Set<Int>
    }

    struct Placement: Equatable {
        let playerID: String
        let card: Card
        let correct: Bool
        /// Set in Pro mode after a right placement.
        fileprivate(set) var naming: Naming?
    }

    struct Naming: Equatable {
        let artistCorrect: Bool
        let titleCorrect: Bool
        let earnedToken: Bool
    }

    struct Choices: Equatable, Encodable {
        let artists: [String]
        let titles: [String]
    }

    enum Stage: Equatable {
        case placing
        /// The placement was right, and the player is picking the artist and title.
        /// The card joins the timeline afterwards, so that it can't give the answer away.
        case naming(Placement, Choices)
        case result(Placement)
        case finished(winners: [String])
    }

    static let swapCost = 1
    static let cardCost = 3
    static let maxTokens = 5

    let target: Int
    let isPro: Bool
    /// In turn order.
    private(set) var players: [Player]
    private(set) var stage = Stage.placing
    /// Counts every turn, so that a late or repeated message can't affect the wrong one.
    private(set) var turn = 1
    private(set) var isTiebreak = false
    private var turnIndex = 0
    private var namingPosition = 0

    /// `players` must be in turn order and `startingCards` must hold one card for each.
    init(players: [(id: String, name: String)], startingCards: [Card], target: Int, isPro: Bool = false) {
        precondition(!players.isEmpty && players.count == startingCards.count)
        self.target = target
        self.isPro = isPro
        self.players = zip(players, startingCards).map { Player(id: $0.id, name: $0.name, cards: [$1], years: [$1.year]) }
    }

    var currentPlayer: Player { players[turnIndex] }
    var nextPlayer: Player { players[(turnIndex + 1) % players.count] }

    /// Someone has reached the target, and the others are taking their last turns.
    var isLastRound: Bool { !isTiebreak && players.contains { $0.cards.count >= target } }

    /// Places `card` at `position`, where 0 is before the first card. `choices` are used in Pro mode.
    mutating func place(_ card: Card, at position: Int, by playerID: String, choices: Choices? = nil) -> Placement? {
        let cards = currentPlayer.cards
        guard stage == .placing, playerID == currentPlayer.id, (0...cards.count).contains(position) else { return nil }
        // Cards from the same year may be in any order.
        let fitsAfter = position == 0 || cards[position - 1].year <= card.year
        let fitsBefore = position == cards.count || card.year <= cards[position].year
        players[turnIndex].years.insert(card.year)
        let placement = Placement(playerID: playerID, card: card, correct: fitsAfter && fitsBefore)
        if placement.correct, isPro, let choices {
            namingPosition = position
            stage = .naming(placement, choices)
        } else {
            if placement.correct { players[turnIndex].cards.insert(card, at: position) }
            stage = .result(placement)
        }
        return placement
    }

    /// Answers with an artist and title, or `nil` when the time is up.
    @discardableResult
    mutating func name(artist: String?, title: String?, by playerID: String) -> Naming? {
        guard case .naming(var placement, _) = stage, playerID == currentPlayer.id else { return nil }
        let artistCorrect = artist == placement.card.artist
        let titleCorrect = title == placement.card.title
        let earnsToken = artistCorrect && titleCorrect && currentPlayer.tokens < Self.maxTokens
        if earnsToken { players[turnIndex].tokens += 1 }
        players[turnIndex].cards.insert(placement.card, at: namingPosition)
        placement.naming = Naming(artistCorrect: artistCorrect, titleCorrect: titleCorrect, earnedToken: earnsToken)
        stage = .result(placement)
        return placement.naming
    }

    func canSpend(_ cost: Int, by playerID: String) -> Bool {
        isPro && stage == .placing && playerID == currentPlayer.id && currentPlayer.tokens >= cost
    }

    /// Pays for another song. The caller plays it.
    mutating func swapSong(by playerID: String) -> Bool {
        guard canSpend(Self.swapCost, by: playerID) else { return false }
        players[turnIndex].tokens -= Self.swapCost
        return true
    }

    /// Pays for `card`, which goes to its right place. The player's turn continues.
    mutating func buy(_ card: Card, by playerID: String) -> Bool {
        guard canSpend(Self.cardCost, by: playerID) else { return false }
        players[turnIndex].tokens -= Self.cardCost
        players[turnIndex].years.insert(card.year)
        let cards = currentPlayer.cards
        players[turnIndex].cards.insert(card, at: cards.firstIndex { $0.year > card.year } ?? cards.count)
        return true
    }

    /// Moves on to the next player, either after a result or to skip someone who isn't there.
    mutating func advance() {
        switch stage {
        case .finished, .naming: return
        case .placing, .result: break
        }
        turn += 1
        turnIndex += 1
        stage = .placing
        guard turnIndex == players.count else { return }
        turnIndex = 0
        guard leaders.cardCount >= target else { return }
        if leaders.ids.count == 1 {
            stage = .finished(winners: leaders.ids)
        } else {
            isTiebreak = true
        }
    }

    /// Ends the game right away. Everyone who shares the lead wins.
    mutating func finish() {
        if case .finished = stage { return }
        // The placement was right, so the card counts.
        name(artist: nil, title: nil, by: currentPlayer.id)
        stage = .finished(winners: leaders.ids)
    }

    private var leaders: (ids: [String], cardCount: Int) {
        let best = players.map(\.cards.count).max() ?? 0
        return (players.filter { $0.cards.count == best }.map(\.id), best)
    }
}

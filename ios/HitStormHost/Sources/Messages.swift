import Foundation

/// Messages from a browser player.
struct ClientMessage: Decodable {
    enum Kind: String, Decodable { case join, select, place, name, swap, buy, ping }
    let type: Kind
    var id: String?
    var name: String?
    /// The version of the page, when joining.
    var version: String?
    var turn: Int?
    var position: Int?
    /// How many cards the player saw when placing, in case the timeline has changed since.
    var cards: Int?
    var artist: String?
    var title: String?
}

/// Everything a player needs to draw the screen, sent after each change.
/// The song is only included once it has been placed, so the answer never reaches a browser early.
struct StateMessage: Encodable {
    struct Player: Encodable {
        let id: String
        let name: String
        let connected: Bool
        let cards: [Card]
        /// Only in Pro mode.
        var tokens: Int?
    }
    struct Result: Encodable {
        let card: Card
        let correct: Bool
        var artistCorrect: Bool?
        var titleCorrect: Bool?
        var earnedToken: Bool?
    }
    /// What the player whose turn it is needs to name the song. The others only get the year.
    struct Naming: Encodable {
        let year: Int
        let secondsLeft: Double
        var choices: Game.Choices?
    }
    enum Screen: String, Encodable { case lobby, placing, naming, result, finished }

    let type = "state"
    /// The receiver's own player id.
    var you: String
    let screen: Screen
    let players: [Player]
    let audio: SongPlayer.Phase
    var target: Int?
    var turn: Int?
    var current: String?
    var notice: String?
    var naming: Naming?
    var result: Result?
    /// Left out until they are revealed.
    var winners: [String]?
}

struct PongMessage: Encodable { let type = "pong" }
struct ErrorMessage: Encodable {
    let type = "error"
    /// A `JoinError`, or a text for a page that is about to reload.
    let message: String
    /// The page is from another version of the app.
    var reload: Bool?
}

// Sent to the browsers by name, since each player's browser shows them in its own language.

enum Notice: String {
    case tiebreak, lastRound

    var text: String {
        switch self {
        case .tiebreak: String(localized: "Tied! Extra round")
        case .lastRound: String(localized: "Last round")
        }
    }
}

enum JoinError: String {
    case noName, nameTaken, gameInProgress, gameFull

    var text: String {
        switch self {
        case .noName: String(localized: "Enter a name")
        case .nameTaken: String(localized: "That name is already taken")
        case .gameInProgress: String(localized: "A game is in progress. Join again when it's over.")
        case .gameFull: String(localized: "The game is full")
        }
    }
}

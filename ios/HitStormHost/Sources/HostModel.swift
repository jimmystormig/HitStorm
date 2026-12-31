import Combine
import UIKit

struct PlayerInfo: Identifiable, Equatable {
    let id: String
    var name: String
    var connected = true
}

/// Runs the game: connects the rules, the music and the players.
@MainActor
final class HostModel: ObservableObject {
    static let shared = HostModel()
    static let targets = [5, 10, 15]
    static let maxPlayers = 8
    private static let hostPlayerID = "host"
    private static let namingSeconds = 45.0

    /// What the current player has selected but not confirmed yet, for the TV.
    struct Pick: Equatable {
        var position: Int?
        var artist: String?
        var title: String?
    }

    /// `nil` in the lobby.
    @Published private(set) var game: Game? {
        didSet {
            if game?.turn != oldValue?.turn || game?.stage != oldValue?.stage
                || game?.currentPlayer.cards.count != oldValue?.currentPlayer.cards.count { pick = Pick() }
        }
    }
    @Published private(set) var pick = Pick()
    /// On a TV the winner is kept secret until the drum roll ends.
    @Published private(set) var winnerIsRevealed = true
    /// In the lobby everyone who is connected, and during a game everyone who takes part.
    @Published private(set) var players: [PlayerInfo] = []
    @Published private(set) var problem: String?
    @Published private(set) var serverProblem: String?
    @Published private(set) var joinURL: String?
    @Published var target = 10 { didSet { broadcast() } }
    @Published var isPro = false
    /// Is the game shown on a TV?
    @Published var isOnTV = false { didSet { songs.isOnTV = isOnTV } }
    /// When the current player must have named the song.
    @Published private(set) var namingDeadline = Date.distantPast
    @Published var playlistID = SongLibrary.playlists[0].id {
        didSet { if playlistID != oldValue { songs.load(playlist.songs) } }
    }

    let songs = SongPlayer()
    private let winnerSound = WinnerSound()
    private let page = PlayerPage()
    private let server: GameServer
    private var clientPlayers: [GameServer.ClientID: String] = [:]
    /// Ends the naming when its time is up, or the result after the song has ended.
    private var timer: Task<Void, Never>?
    private var needsServerStart = true

    init() {
        server = GameServer(page: page.html)
        server.onMessage = { [weak self] in self?.received($1, from: $0) }
        server.onDisconnect = { [weak self] in self?.disconnected($0) }
        server.onStatus = { [weak self] in self?.serverProblem = $0 }
        songs.onChange = { [weak self] in
            self?.objectWillChange.send()
            self?.broadcast()
            self?.continueIfSongIsOver(after: .seconds(1))
        }
        songs.onOutOfSongs = { [weak self] in self?.endGame() }
        // The next song is for the next player, or for the current one after a swap.
        songs.yearsToAvoid = { [weak self] in
            guard let game = self?.game else { return [] }
            return game.currentPlayer.years.union(game.nextPlayer.years)
        }
        songs.load(playlist.songs)
    }

    var playlist: Playlist { SongLibrary.playlists.first { $0.id == playlistID } ?? SongLibrary.playlists[0] }

    // MARK: - App lifecycle

    func becameActive() {
        // Players only stay connected while the app runs, so don't let the screen lock.
        UIApplication.shared.isIdleTimerDisabled = true
        joinURL = LocalAddress.current().map { "http://\($0):\(GameServer.httpPort)" }
        if needsServerStart {
            needsServerStart = false
            server.start()
        }
    }

    func enteredBackground() {
        // iOS may suspend the app and leave the sockets dead. Players reconnect by themselves.
        needsServerStart = true
    }

    // MARK: - Game

    func startGame() {
        guard game == nil, !players.isEmpty else { return }
        guard let cards = songs.draw(players.count) else {
            problem = String(localized: "This playlist has too few songs")
            return
        }
        problem = nil
        players.shuffle()
        game = Game(players: players.map { ($0.id, $0.name) }, startingCards: cards.map(\.card), target: target, isPro: isPro)
        songs.playNext()
        broadcast()
    }

    /// Can the current player place the song now?
    var canPlace: Bool {
        game?.stage == .placing && songs.current != nil && [.playing, .paused, .ended].contains(songs.phase)
    }

    var isHostsTurn: Bool { game?.currentPlayer.id == Self.hostPlayerID }

    func pickAsHost(_ pick: Pick) { select(pick, by: Self.hostPlayerID) }

    private func select(_ new: Pick, by playerID: String) {
        guard let game, playerID == game.currentPlayer.id else { return }
        switch game.stage {
        case .placing: pick = Pick(position: new.position)
        case .naming: pick = Pick(artist: new.artist, title: new.title)
        default: break
        }
    }

    func placeAsHost(at position: Int) { place(at: position, by: Self.hostPlayerID) }

    private func place(at position: Int, by playerID: String) {
        guard canPlace, let song = songs.current,
              game?.place(song.card, at: position, by: playerID, choices: song.choices(from: playlist.songs)) != nil
        else { return }
        if case .naming = game?.stage {
            namingDeadline = Date().addingTimeInterval(Self.namingSeconds)
            startTimer(.seconds(Self.namingSeconds)) { $0.name(artist: nil, title: nil, by: playerID) }
        } else {
            showResult()
        }
        broadcast()
    }

    func nameAsHost(artist: String, title: String) { name(artist: artist, title: title, by: Self.hostPlayerID) }

    private func name(artist: String?, title: String?, by playerID: String) {
        guard game?.name(artist: artist, title: title, by: playerID) != nil else { return }
        showResult()
        broadcast()
    }

    /// Lets the song and video play on until the host continues or the song ends.
    private func showResult() {
        timer?.cancel()
        songs.showVideo()
        // Leaves time to read the answer if the song is already over.
        continueIfSongIsOver(after: .seconds(6))
    }

    private func continueIfSongIsOver(after delay: Duration) {
        guard case .result = game?.stage, songIsOver else { return }
        startTimer(delay) { if $0.songIsOver { $0.nextTurn() } }
    }

    private var songIsOver: Bool { songs.phase == .ended || songs.phase == .failed }

    private func startTimer(_ duration: Duration, action: @escaping (HostModel) -> Void) {
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: duration, tolerance: .milliseconds(100))
            if !Task.isCancelled, let self { action(self) }
        }
    }

    // MARK: - Tokens

    func hostCanSpend(_ cost: Int) -> Bool { canPlace && game?.canSpend(cost, by: Self.hostPlayerID) == true }
    func swapSongAsHost() { swapSong(by: Self.hostPlayerID) }
    func buyCardAsHost() { buyCard(by: Self.hostPlayerID) }

    private func swapSong(by playerID: String) {
        // Requiring a song that can be placed also stops a double tap from paying twice.
        guard canPlace, game?.swapSong(by: playerID) == true else { return }
        songs.playNext()
        broadcast()
    }

    private func buyCard(by playerID: String) {
        guard canPlace, let game, game.canSpend(Game.cardCost, by: playerID),
              let card = songs.draw(1, avoiding: game.currentPlayer.years)?.first?.card else { return }
        _ = self.game?.buy(card, by: playerID)
        broadcast()
    }

    // MARK: - Turns

    func nextTurn() {
        guard case .result = game?.stage else { return }
        timer?.cancel()
        game?.advance()
        if case .finished = game?.stage { revealWinner() } else { songs.playNext() }
        broadcast()
    }

    /// Passes the same song on to the next player.
    func skipTurn() {
        guard game?.stage == .placing else { return }
        game?.advance()
        if case .finished = game?.stage { revealWinner() }
        broadcast()
    }

    func retrySong() {
        guard game?.stage == .placing, songs.phase == .failed else { return }
        songs.playNext()
    }

    func endGame() {
        guard game != nil else { return }
        timer?.cancel()
        game?.finish()
        revealWinner()
        broadcast()
    }

    private func revealWinner() {
        // Before anything is sent to the players, which stopping the song does.
        winnerIsRevealed = !isOnTV
        songs.stop()
        guard isOnTV else { return }
        winnerSound.play { [weak self] in
            self?.winnerIsRevealed = true
            self?.broadcast()
        }
    }

    /// How loud each frequency band of what is playing is right now, for the visualizer.
    func levels() -> [Float]? { songs.levels() ?? winnerSound.levels() }

    func backToLobby() {
        guard case .finished = game?.stage else { return }
        winnerSound.stop()
        game = nil
        players.removeAll { !$0.connected }
        songs.load(playlist.songs)
        broadcast()
    }

    // MARK: - Players

    /// The host can play too, on this iPhone, without going through the server.
    var hostHasJoined: Bool { players.contains { $0.id == Self.hostPlayerID } }

    func isHost(_ player: PlayerInfo) -> Bool { player.id == Self.hostPlayerID }

    func joinAsHost(name: String) {
        guard !hostHasJoined else { return }
        problem = add(id: Self.hostPlayerID, name: name).error?.text
    }

    func leaveAsHost() {
        guard game == nil else { return }
        players.removeAll { $0.id == Self.hostPlayerID }
        broadcast()
    }

    /// Adds a player, or finds the one they already are. Returns the player's id, or why it isn't possible.
    private func add(id: String, name: String) -> (id: String?, error: JoinError?) {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
        guard !name.isEmpty else { return (nil, .noName) }

        if let index = players.firstIndex(where: { $0.id == id }) {
            players[index].connected = true
            return (id, nil)
        }
        if let index = players.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) {
            // Someone who switched browser or phone can take their place back.
            guard !players[index].connected else { return (nil, .nameTaken) }
            players[index].connected = true
            return (players[index].id, nil)
        }
        guard game == nil else { return (nil, .gameInProgress) }
        guard players.count < Self.maxPlayers else { return (nil, .gameFull) }
        players.append(PlayerInfo(id: id, name: name))
        broadcast()
        return (id, nil)
    }

    private func received(_ message: ClientMessage, from client: GameServer.ClientID) {
        switch message.type {
        case .ping:
            server.send(PongMessage(), to: client)
        case .join:
            guard message.version == page.version else {
                return server.send(ErrorMessage(message: "The game has been updated. Reload this page to play.",
                                                reload: true), to: client)
            }
            guard let id = message.id, (8...64).contains(id.count) else { return }
            let added = add(id: id, name: message.name ?? "")
            guard let player = added.id else {
                return server.send(ErrorMessage(message: (added.error ?? .gameFull).rawValue), to: client)
            }
            clientPlayers[client] = player
            broadcast()
        case .place:
            guard let player = clientPlayers[client], let position = message.position,
                  message.turn == game?.turn, message.cards == game?.currentPlayer.cards.count else { return }
            place(at: position, by: player)
        case .select:
            guard let player = clientPlayers[client], message.turn == game?.turn,
                  message.cards == game?.currentPlayer.cards.count else { return }
            select(Pick(position: message.position, artist: message.artist, title: message.title), by: player)
        case .name, .swap, .buy:
            guard let player = clientPlayers[client], message.turn == game?.turn else { return }
            switch message.type {
            case .name: name(artist: message.artist, title: message.title, by: player)
            case .swap: swapSong(by: player)
            default: buyCard(by: player)
            }
        }
    }

    private func disconnected(_ client: GameServer.ClientID) {
        guard let id = clientPlayers.removeValue(forKey: client),
              !clientPlayers.values.contains(id), // already back on a new connection
              let index = players.firstIndex(where: { $0.id == id }) else { return }
        if game == nil {
            players.remove(at: index)
        } else {
            players[index].connected = false
        }
        broadcast()
    }

    func isConnected(_ playerID: String) -> Bool { players.first { $0.id == playerID }?.connected ?? false }

    // MARK: - State for browsers

    private func broadcast() {
        var message = state()
        for (client, player) in clientPlayers {
            message.you = player
            if case .naming(_, let choices) = game?.stage {
                message.naming?.choices = player == game?.currentPlayer.id ? choices : nil
            }
            server.send(message, to: client)
        }
    }

    private func state() -> StateMessage {
        guard let game else {
            return StateMessage(you: "", screen: .lobby, players: players.map {
                .init(id: $0.id, name: $0.name, connected: $0.connected, cards: [])
            }, audio: songs.phase, target: target)
        }
        let screen: StateMessage.Screen
        var naming: StateMessage.Naming?
        var result: StateMessage.Result?
        var winners: [String]?
        switch game.stage {
        case .placing:
            screen = .placing
        case .naming(let placement, _):
            screen = .naming
            naming = .init(year: placement.card.year, secondsLeft: max(0, namingDeadline.timeIntervalSinceNow))
        case .result(let placement):
            screen = .result
            result = .init(card: placement.card, correct: placement.correct,
                           artistCorrect: placement.naming?.artistCorrect, titleCorrect: placement.naming?.titleCorrect,
                           earnedToken: placement.naming?.earnedToken)
        case .finished(let ids):
            screen = .finished
            winners = winnerIsRevealed ? ids : nil
        }
        return StateMessage(you: "", screen: screen, players: game.players.map {
            .init(id: $0.id, name: $0.name, connected: isConnected($0.id), cards: $0.cards, tokens: game.isPro ? $0.tokens : nil)
        }, audio: songs.phase, target: game.target, turn: game.turn, current: game.currentPlayer.id,
           notice: game.notice?.rawValue, naming: naming, result: result, winners: winners)
    }
}

extension Game {
    func winnerText(_ winners: [String]) -> String {
        let names = players.filter { winners.contains($0.id) }.map(\.name)
        let list = names.formatted(.list(type: .and))
        return names.count == 1 ? String(localized: "\(list) wins!") : String(localized: "\(list) share the win!")
    }

    var notice: Notice? { isTiebreak ? .tiebreak : isLastRound ? .lastRound : nil }

    /// What is said below whose turn it is.
    var subtitle: String { notice?.text ?? String(localized: "First to \(target) cards") }
}

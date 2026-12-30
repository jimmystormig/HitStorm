import SwiftUI

struct HostView: View {
    @ObservedObject var model: HostModel

    var body: some View {
        Group {
            if let game = model.game {
                if case .finished(let winners) = game.stage {
                    FinishedView(model: model, game: game, winners: winners)
                } else {
                    GameView(model: model, game: game)
                }
            } else {
                LobbyView(model: model)
            }
        }
        .background(Color(red: 0.06, green: 0.05, blue: 0.12))
        .safeAreaInset(edge: .top) {
            if let problem = model.serverProblem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(.orange).padding(.horizontal)
            }
        }
    }
}

// MARK: - Lobby

private struct LobbyView: View {
    @ObservedObject var model: HostModel
    @AppStorage("hostName") private var hostName = ""
    @FocusState private var editingName: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                JoinCode(url: model.joinURL)
                settings
                TVAndSound(model: model)
                hostSeat
                players
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if let problem = model.problem {
                    Text(problem).font(.footnote).foregroundStyle(.orange)
                }
                BigButton("Start game", action: model.startGame).disabled(model.players.isEmpty)
            }
            .padding()
            .background(.ultraThinMaterial)
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Playlist")
                Spacer()
                Picker("Playlist", selection: $model.playlistID) {
                    ForEach(SongLibrary.playlists) { Text("\($0.name) (\($0.songs.count))").tag($0.id) }
                }
            }
            Picker("Mode", selection: $model.isPro) {
                Text("Classic").tag(false)
                Text("Pro").tag(true)
            }
            .pickerStyle(.segmented)
            if model.isPro {
                Text("Name the artist and title to earn tokens. Swap a song for 1 token, or get a card for 3.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Text("Cards to win")
            Picker("Cards to win", selection: $model.target) {
                ForEach(HostModel.targets, id: \.self) { Text("\($0)").tag($0) }
            }
            .pickerStyle(.segmented)
        }
        .panel()
    }

    @ViewBuilder private var hostSeat: some View {
        if model.hostHasJoined {
            Button("Don't play on this iPhone", action: model.leaveAsHost).buttonStyle(.bordered)
        } else {
            HStack {
                TextField("Your name", text: $hostName)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .focused($editingName)
                    .submitLabel(.join)
                    .onSubmit(joinAsHost)
                Button("Play on this iPhone", action: joinAsHost)
                    .buttonStyle(.bordered)
                    .disabled(hostName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private var players: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Players").font(.headline)
            if model.players.isEmpty { Text("Nobody has joined yet").foregroundStyle(.secondary) }
            ForEach(model.players) { Label($0.name, systemImage: "person.fill") }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func joinAsHost() {
        editingName = false
        model.joinAsHost(name: hostName)
    }
}

// MARK: - Game

private struct GameView: View {
    @ObservedObject var model: HostModel
    let game: Game
    @State private var selected: Int?
    @State private var artist: String?
    @State private var title: String?
    @State private var showsJoinCode = false
    @State private var showsTVAndSound = false
    @State private var confirmsEnd = false

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                header
                audio
                switch game.stage {
                case .naming(let placement, let choices): naming(placement, choices)
                case .result(let placement): ResultView(placement: placement, name: game.currentPlayer.name)
                default: EmptyView()
                }
                timeline
                Standings(model: model, game: game)
            }
            .padding()
        }
        .safeAreaInset(edge: .bottom) { action }
        .onChange(of: game.turn) { (selected, artist, title) = (nil, nil, nil) }
        .onChange(of: game.currentPlayer.cards.count) { selected = nil }
        .onChange(of: HostModel.Pick(position: selected, artist: artist, title: title)) { model.pickAsHost($1) }
        .sensoryFeedback(trigger: game.turn, { _, _ in model.isHostsTurn ? .impact : nil })
        .sheet(isPresented: $showsJoinCode) {
            JoinCode(url: model.joinURL).presentationDetents([.medium])
        }
        .sheet(isPresented: $showsTVAndSound) {
            TVAndSound(model: model).padding().presentationDetents([.medium])
        }
        .confirmationDialog("End the game now?", isPresented: $confirmsEnd, titleVisibility: .visible) {
            Button("End game", role: .destructive, action: model.endGame)
        } message: {
            Text("Whoever has the most cards wins.")
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.isHostsTurn ? "Your turn" : "\(game.currentPlayer.name)'s turn").font(.title.bold())
                Text(game.notice ?? "First to \(game.target) cards")
                    .foregroundStyle(game.notice == nil ? Color.secondary : .yellow)
            }
            Spacer()
            Menu {
                Button("Show join code", systemImage: "qrcode") { showsJoinCode = true }
                Button("TV and sound", systemImage: "tv") { showsTVAndSound = true }
                Button("Skip \(game.currentPlayer.name)'s turn", systemImage: "forward", action: model.skipTurn)
                    .disabled(game.stage != .placing)
                Button("End game", systemImage: "xmark", role: .destructive) { confirmsEnd = true }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title2).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Game menu")
        }
    }

    private var audio: some View {
        HStack {
            Text(audioText).foregroundStyle(model.songs.phase == .failed ? .orange : .secondary).font(.subheadline)
            Spacer()
            if model.songs.phase == .failed, game.stage == .placing {
                Button("Try another", action: model.retrySong).buttonStyle(.bordered)
            } else {
                Button(model.songs.phase == .playing ? "Pause" : "Play",
                       systemImage: model.songs.phase == .playing ? "pause.fill" : "play.fill",
                       action: model.songs.togglePlayback)
                    .labelStyle(.iconOnly).font(.title2).frame(width: 44, height: 44)
                    .disabled(model.songs.current == nil || model.songs.phase == .loading)
            }
            RoutePicker().frame(width: 44, height: 44).accessibilityLabel("AirPlay")
        }
        .panel()
    }

    private var audioText: String {
        switch model.songs.phase {
        case .idle, .loading: "Loading song…"
        case .playing: "Now playing"
        case .paused: "Paused"
        case .ended: "Song finished"
        case .failed: model.songs.problem ?? "The song couldn't be loaded"
        }
    }

    private func naming(_ placement: Game.Placement, _ choices: Game.Choices) -> some View {
        VStack(spacing: 12) {
            Label("Right! It's from \(String(placement.card.year))", systemImage: "checkmark.circle.fill")
                .font(.headline).foregroundStyle(.green)
            HStack {
                Text(model.isHostsTurn ? "Name both to earn a token" : "\(game.currentPlayer.name) is naming the song")
                Text(timerInterval: Date.now...max(.now, model.namingDeadline), countsDown: true)
                    .monospacedDigit().bold().fixedSize()
            }
            if model.isHostsTurn {
                ChoiceList(heading: "Artist", choices: choices.artists, selected: $artist)
                ChoiceList(heading: "Title", choices: choices.titles, selected: $title)
            }
        }
        .panel()
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.isHostsTurn, game.isPro, game.stage == .placing {
                HStack {
                    Button("Swap song · 1 token", action: model.swapSongAsHost)
                        .disabled(!model.hostCanSpend(Game.swapCost))
                    Button("Free card · 3 tokens", action: model.buyCardAsHost)
                        .disabled(!model.hostCanSpend(Game.cardCost))
                }
                .buttonStyle(.bordered).font(.subheadline)
            }
            Text(!model.isHostsTurn ? "\(game.currentPlayer.name)'s timeline"
                 : game.stage == .placing ? "Where does this song belong?" : "Your timeline")
                .font(.headline)
            Timeline(cards: game.currentPlayer.cards,
                     selected: model.isHostsTurn && game.stage == .placing ? $selected : nil)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var action: some View {
        if case .result = game.stage {
            BigButton("Next song", action: model.nextTurn).padding().background(.ultraThinMaterial)
        } else if case .naming = game.stage {
            if model.isHostsTurn {
                BigButton("Answer") { if let artist, let title { model.nameAsHost(artist: artist, title: title) } }
                    .disabled(artist == nil || title == nil)
                    .padding().background(.ultraThinMaterial)
            }
        } else if model.isHostsTurn {
            BigButton(selected == nil ? "Choose a place" : "Place here") {
                if let selected { model.placeAsHost(at: selected) }
            }
            .disabled(selected == nil || !model.canPlace)
            .padding().background(.ultraThinMaterial)
        }
    }
}

private struct ResultView: View {
    let placement: Game.Placement
    let name: String

    var body: some View {
        VStack(spacing: 4) {
            Label(placement.correct ? "Right! \(name) keeps the card" : "Wrong! \(name) loses the card",
                  systemImage: placement.correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.headline)
                .foregroundStyle(placement.correct ? .green : .red)
            Text(String(placement.card.year)).font(.system(size: 52, weight: .bold))
            Text(placement.card.title).font(.headline)
            Text(placement.card.artist).foregroundStyle(.secondary)
            if let naming = placement.naming {
                Text("Artist \(naming.artistCorrect ? "✓" : "✗")   Title \(naming.titleCorrect ? "✓" : "✗")")
                    .accessibilityLabel("Artist \(naming.artistCorrect ? "right" : "wrong"), title \(naming.titleCorrect ? "right" : "wrong")")
                if naming.earnedToken { Text("+1 token").bold().foregroundStyle(.yellow) }
            }
        }
        .multilineTextAlignment(.center)
        .panel()
    }
}

private struct ChoiceList: View {
    let heading: String
    let choices: [String]
    @Binding var selected: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(heading).font(.subheadline).foregroundStyle(.secondary)
            ForEach(choices, id: \.self) { choice in
                Button { selected = choice } label: {
                    Text(choice).frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 8)
                        .background(selected == choice ? AnyShapeStyle(.tint) : AnyShapeStyle(.white.opacity(0.1)),
                                    in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected == choice ? .isSelected : [])
            }
        }
    }
}

/// The cards from oldest to newest. With `selected`, the gaps between them can be chosen.
private struct Timeline: View {
    let cards: [Card]
    var selected: Binding<Int?>?

    var body: some View {
        VStack(spacing: 6) {
            ForEach(0...cards.count, id: \.self) { position in
                if let selected { gap(position, selected) }
                if position < cards.count { row(cards[position]) }
            }
        }
    }

    private func row(_ card: Card) -> some View {
        HStack(spacing: 14) {
            Text(String(card.year)).font(.title3.bold().monospacedDigit())
            VStack(alignment: .leading) {
                Text(card.title).font(.subheadline.weight(.semibold))
                Text(card.artist).font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private func gap(_ position: Int, _ selected: Binding<Int?>) -> some View {
        let isSelected = selected.wrappedValue == position
        return Button { selected.wrappedValue = position } label: {
            Text(gapLabel(position)).font(.subheadline)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.tint, style: .init(dash: isSelected ? [] : [5])) }
                .foregroundStyle(isSelected ? .white : .accentColor)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func gapLabel(_ position: Int) -> String {
        if position == 0 { return "Before \(cards[0].year)" }
        if position == cards.count { return "After \(cards[position - 1].year)" }
        return "\(cards[position - 1].year) – \(cards[position].year)"
    }
}

private struct Standings: View {
    @ObservedObject var model: HostModel
    let game: Game

    var body: some View {
        VStack(spacing: 10) {
            ForEach(game.players) { player in
                HStack {
                    Image(systemName: "play.fill").font(.caption)
                        .opacity(player.id == game.currentPlayer.id && !isFinished ? 1 : 0)
                    Text(player.name)
                    if !model.isConnected(player.id) {
                        Text("Disconnected").font(.caption).foregroundStyle(.orange)
                    }
                    Spacer()
                    if game.isPro {
                        Label("\(player.tokens)", systemImage: "circle.circle.fill").foregroundStyle(.yellow)
                            .accessibilityLabel("\(player.tokens) tokens")
                    }
                    Text("\(player.cards.count)").bold().monospacedDigit().frame(minWidth: 28, alignment: .trailing)
                        .accessibilityLabel("\(player.cards.count) cards")
                }
                .accessibilityElement(children: .combine)
            }
        }
        .panel()
    }

    private var isFinished: Bool { if case .finished = game.stage { true } else { false } }
}

// MARK: - Finished

private struct FinishedView: View {
    @ObservedObject var model: HostModel
    let game: Game
    let winners: [String]

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "trophy.fill").font(.system(size: 60)).foregroundStyle(.yellow).padding(.top, 40)
                Text(model.winnerIsRevealed ? game.winnerText(winners) : "And the winner is…")
                    .font(.largeTitle.bold()).multilineTextAlignment(.center)
                Standings(model: model, game: game)
            }
            .padding()
        }
        .safeAreaInset(edge: .bottom) {
            BigButton("Back to lobby", action: model.backToLobby).disabled(!model.winnerIsRevealed).padding()
        }
    }
}

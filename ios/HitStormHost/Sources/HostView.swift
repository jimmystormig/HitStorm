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
        .background(Color.stage)
        .tint(.accent)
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
            VStack(spacing: 16) {
                Text(verbatim: "HitStorm").font(.system(.largeTitle, weight: .heavy))
                    .accessibilityAddTraits(.isHeader)
                players
                settings
                TVAndSound(model: model)
            }
            .padding(.horizontal)
            .padding(.bottom)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        // Keeps what scrolls away from the clock and the battery.
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 10)
                Color.black.ignoresSafeArea(edges: .bottom)
            }
        }
        .background(alignment: .top) {
            LinearGradient(colors: [.accent.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 420).ignoresSafeArea()
        }
        .safeAreaInset(edge: .bottom) {
            // Only the name field matters while the keyboard is up.
            if editingName {
                Color.clear.frame(height: 20)
            } else {
                VStack(spacing: 8) {
                    if let problem = model.problem {
                        Text(problem).font(.footnote).foregroundStyle(.orange)
                    }
                    BigButton("Start game", action: model.startGame).disabled(model.players.isEmpty)
                }
                .frame(maxWidth: 528)
                .padding()
                .frame(maxWidth: .infinity)
                .background {
                    LinearGradient(stops: [.init(color: .stage.opacity(0), location: 0), .init(color: .stage, location: 0.3)],
                                   startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea()
                }
            }
        }
        .animation(.snappy, value: model.players)
        .animation(.snappy, value: model.isPro)
    }

    // MARK: Players

    /// Everything about who is playing: how to join, who has, and the host's own seat.
    private var players: some View {
        VStack(spacing: 16) {
            JoinCode(url: model.joinURL)
            Divider()
            HStack {
                Text("Players").font(.headline)
                Spacer()
                Text(verbatim: "\(model.players.count)/\(HostModel.maxPlayers)")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            if model.players.isEmpty {
                Text("Nobody has joined yet").font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    ForEach(model.players) { chip($0) }
                }
            }
            if !model.hostHasJoined { hostSeat }
        }
        .panel()
    }

    private func chip(_ player: PlayerInfo) -> some View {
        let isHost = model.isHost(player)
        return HStack(spacing: 8) {
            Image(systemName: isHost ? "iphone" : "person.fill").font(.footnote).foregroundStyle(.secondary)
            Text(player.name).font(.subheadline.weight(.semibold)).lineLimit(1)
            Spacer(minLength: 0)
            if isHost {
                Button(action: model.leaveAsHost) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Don't play on this iPhone")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, isHost ? 0 : 14)
        .frame(minHeight: 44)
        .background(.white.opacity(0.1), in: Capsule())
        .transition(.scale.combined(with: .opacity))
    }

    private var hostSeat: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Play on this iPhone").font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                TextField("Your name", text: $hostName)
                    .autocorrectionDisabled()
                    .focused($editingName)
                    .submitLabel(.join)
                    .onSubmit(joinAsHost)
                    .frame(minHeight: 44)
                Button(action: joinAsHost) {
                    Text("Join").font(.subheadline.bold()).padding(.horizontal, 18).frame(minHeight: 40)
                        .background(hasName ? AnyShapeStyle(.tint) : AnyShapeStyle(.white.opacity(0.1)), in: Capsule())
                        .foregroundStyle(hasName ? .primary : .secondary)
                }
                .buttonStyle(.plain)
                .disabled(!hasName)
            }
            .padding(.leading, 18)
            .padding([.vertical, .trailing], 4)
            .background(.black.opacity(0.3), in: Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(0.12)) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hasName: Bool { !hostName.trimmingCharacters(in: .whitespaces).isEmpty }

    private func joinAsHost() {
        editingName = false
        model.joinAsHost(name: hostName)
    }

    // MARK: Settings

    private var settings: some View {
        VStack(spacing: 14) {
            playlist
            Divider()
            row("Mode") {
                Picker("Mode", selection: $model.isPro) {
                    Text("Classic").tag(false)
                    Text("Pro").tag(true)
                }
            }
            if model.isPro {
                Text("Name the artist and title to earn tokens. Swap a song for 1 token, or get a card for 3.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            row("Cards to win") {
                Picker("Cards to win", selection: $model.target) {
                    ForEach(HostModel.targets, id: \.self) { Text(verbatim: "\($0)").tag($0) }
                }
            }
        }
        .panel()
    }

    /// The whole row opens the menu, and a long name gets the full width.
    private var playlist: some View {
        Menu {
            Picker("Playlist", selection: $model.playlistID) {
                ForEach(SongLibrary.playlists) { playlist in
                    // A menu shows the second text as a subtitle.
                    Button {} label: {
                        Text(playlist.name)
                        Text("\(playlist.songs.count) songs")
                    }
                    .tag(playlist.id)
                }
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Playlist").font(.subheadline).foregroundStyle(.secondary)
                    Text(model.playlist.name).font(.headline).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Text("\(model.playlist.songs.count) songs").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func row(_ title: LocalizedStringKey, @ViewBuilder picker: () -> some View) -> some View {
        HStack(spacing: 12) {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
            picker().pickerStyle(.segmented).frame(width: 180)
        }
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
                Text(game.subtitle)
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
                Button("Try another", action: model.retrySong).buttonStyle(.bordered).tint(.white)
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
        case .idle, .loading: String(localized: "Loading song…")
        case .playing: String(localized: "Now playing")
        case .paused: String(localized: "Paused")
        case .ended: String(localized: "Song finished")
        case .failed: model.songs.problem ?? String(localized: "The song couldn't be loaded")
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
                .buttonStyle(.bordered).tint(.white).font(.subheadline)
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
                NamingMarks(naming: naming).padding(.top, 8)
            }
        }
        .multilineTextAlignment(.center)
        .panel()
    }
}

private struct ChoiceList: View {
    let heading: LocalizedStringKey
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
                .foregroundStyle(.white)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func gapLabel(_ position: Int) -> String {
        if position == 0 { return String(localized: "Before \(String(cards[0].year))") }
        if position == cards.count { return String(localized: "After \(String(cards[position - 1].year))") }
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
                        Label(String(player.tokens), systemImage: "circle.circle.fill").foregroundStyle(.yellow)
                            .accessibilityLabel("\(player.tokens) tokens")
                    }
                    Text(String(player.cards.count)).bold().monospacedDigit().frame(minWidth: 28, alignment: .trailing)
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
                Text(model.winnerIsRevealed ? game.winnerText(winners) : String(localized: "And the winner is…"))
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

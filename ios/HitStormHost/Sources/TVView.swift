import SwiftUI

/// What everyone sees on the TV. Never shows a song before it has been answered.
struct TVView: View {
    @ObservedObject var model: HostModel
    private static let size = CGSize(width: 1920, height: 1080)
    private static let ringSize = 740.0
    /// Shared, so that everything moves on the same beat.
    @State private var motion = MusicMotion(bandCount: AudioSpectrum.bandCount)

    var body: some View {
        GeometryReader { geometry in
            content
                .frame(width: Self.size.width, height: Self.size.height)
                .scaleEffect(min(geometry.size.width / Self.size.width, geometry.size.height / Self.size.height))
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .background {
            ZStack {
                Color(red: 0.03, green: 0.02, blue: 0.08)
                GeometryReader { geometry in
                    RadialGradient(gradient: .fading(Color(hue: hue, saturation: 0.8, brightness: 0.55).opacity(0.6)),
                                   center: UnitPoint(x: 0.5, y: 0.38), startRadius: 0, endRadius: geometry.size.width * 0.75)
                    if showsStorm { storm(geometry.size).transition(.opacity) }
                }
            }
            .animation(.easeInOut(duration: 1.5), value: hue)
            .animation(.easeInOut(duration: 0.6), value: showsStorm)
        }
        .overlay { if !showsVideo { Grain() } }
        .ignoresSafeArea()
        .fontDesign(.rounded)
    }

    private var showsVideo: Bool { model.songs.shownVideo != nil }

    /// The video, and the winner with the confetti, get all the attention.
    private var showsStorm: Bool { !showsVideo && !showsWinner }

    private var showsWinner: Bool {
        if case .finished = model.game?.stage { model.winnerIsRevealed } else { false }
    }

    /// Streams out from the QR code in the lobby, from the ring during a turn, and from the middle during the drum roll.
    private func storm(_ size: CGSize) -> some View {
        var source = (x: Self.size.width / 2, y: Self.ringSize / 2, radius: Self.ringSize / 2 * Visualizer.ringRadius)
        if model.game == nil { source = (450, 490, 230) }
        if case .finished = model.game?.stage { source.y = 420 }
        // The content is scaled to fit in the middle.
        let scale = min(size.width / Self.size.width, size.height / Self.size.height) / size.height
        return Storm(motion: motion, hue: hue,
                     center: CGPoint(x: size.width / size.height / 2 + (source.x - Self.size.width / 2) * scale,
                                     y: 0.5 + (source.y - Self.size.height / 2) * scale),
                     radius: source.radius * scale, levels: model.levels)
    }

    /// Each turn gets its own colour.
    private var hue: Double { (0.72 + Double(model.game?.turn ?? 0) * 0.13).truncatingRemainder(dividingBy: 1) }

    @ViewBuilder private var content: some View {
        if let game = model.game {
            if case .finished(let winners) = game.stage {
                finished(game, winners)
            } else {
                turn(game)
            }
        } else {
            lobby
        }
    }

    private func visualizer(_ style: Visualizer.Style) -> some View {
        Visualizer(style: style, hue: hue, levels: model.levels, motion: motion)
    }

    // MARK: - Lobby

    private var lobby: some View {
        ZStack {
            visualizer(.line).opacity(0.5).frame(height: 420).frame(maxHeight: .infinity, alignment: .bottom)
            HStack(spacing: 120) {
                VStack(spacing: 28) {
                    if let url = model.joinURL {
                        QRCode(text: url).frame(width: 460, height: 460)
                        Text(url).font(.system(size: 40, weight: .semibold, design: .monospaced))
                    } else {
                        Text("Connect the iPhone to Wi-Fi").font(.system(size: 40))
                    }
                }
                VStack(alignment: .leading, spacing: 24) {
                    Text(verbatim: "HitStorm").font(.system(size: 130, weight: .heavy))
                    Text("Scan to join on the same Wi-Fi").font(.system(size: 42)).foregroundStyle(.secondary)
                    Text(model.isPro ? "Pro · First to \(model.target) cards" : "Classic · First to \(model.target) cards")
                        .font(.system(size: 42, weight: .semibold)).foregroundStyle(.yellow)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 20), GridItem(.flexible())], spacing: 20) {
                        ForEach(model.players) { player in
                            Text(player.name).font(.system(size: 40, weight: .bold)).lineLimit(1)
                                .frame(maxWidth: .infinity).frame(height: 84)
                                .background(.white.opacity(0.12), in: Capsule())
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .frame(height: 400, alignment: .top)
                }
                .frame(width: 900)
            }
        }
        .animation(.spring, value: model.players)
    }

    // MARK: - Turn

    private func turn(_ game: Game) -> some View {
        ZStack {
            if case .result(let placement) = game.stage, let video = model.songs.shownVideo {
                reveal(placement, game, video).transition(.opacity)
            } else {
                ZStack(alignment: .top) {
                    ZStack {
                        visualizer(.ring)
                        center(game).scaleEffect(0.9)
                    }
                    .frame(width: Self.ringSize, height: Self.ringSize)
                    HStack(alignment: .top) {
                        heading(game).frame(width: 520, alignment: .leading)
                        Spacer()
                        standings(game, game.players, highlighted: [game.currentPlayer.id]).frame(width: 440)
                    }
                    .padding(.top, 56)
                    table(game).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 50)
                }
                .padding(.horizontal, 80)
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.6), value: showsVideo)
    }

    private func heading(_ game: Game) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(game.currentPlayer.name)'s turn").font(.system(size: 76, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.6)
            Text(game.subtitle).font(.system(size: 36, weight: .medium))
                .foregroundStyle(game.notice == nil ? Color.secondary : .yellow)
        }
    }

    /// The text in the middle of the ring.
    @ViewBuilder private func center(_ game: Game) -> some View {
        VStack(spacing: 2) {
            switch game.stage {
            case .naming(let placement, _):
                Text(String(placement.card.year)).font(.system(size: 140, weight: .heavy))
                Text("Artist and title?").font(.system(size: 36)).foregroundStyle(.secondary)
                Text(timerInterval: Date.now...max(.now, model.namingDeadline), countsDown: true)
                    .font(.system(size: 68, weight: .bold)).monospacedDigit().foregroundStyle(.yellow)
                    .multilineTextAlignment(.center)
            case .result(let placement):
                verdict(placement).font(.system(size: 38, weight: .bold))
                Text(String(placement.card.year)).font(.system(size: 124, weight: .heavy))
                Text(placement.card.title).font(.system(size: 40, weight: .bold)).lineLimit(2)
                Text(placement.card.artist).font(.system(size: 32)).foregroundStyle(.secondary).lineLimit(2)
                    .frame(width: 270) // The circle is narrower here.
            default:
                switch model.songs.phase {
                case .playing, .ended: Text(verbatim: "?").font(.system(size: 250, weight: .heavy))
                case .paused: Image(systemName: "pause.fill").font(.system(size: 110))
                case .failed: Text("The song didn't load").font(.system(size: 34, weight: .semibold))
                case .idle, .loading: Text("Next song…").font(.system(size: 40, weight: .semibold)).foregroundStyle(.secondary)
                }
            }
        }
        .multilineTextAlignment(.center).minimumScaleFactor(0.6)
        .frame(width: 350, height: 360)
    }

    private func verdict(_ placement: Game.Placement) -> some View {
        Label(placement.correct ? "Right!" : "Wrong!", systemImage: placement.correct ? "checkmark.circle.fill" : "xmark.circle.fill")
            .foregroundStyle(placement.correct ? .green : .red)
    }

    // MARK: - Reveal

    private func reveal(_ placement: Game.Placement, _ game: Game, _ video: SongVideo) -> some View {
        ZStack(alignment: .bottomLeading) {
            VideoView(player: video.player)
            LinearGradient(gradient: .fading(.black.opacity(0.9)), startPoint: .bottom, endPoint: UnitPoint(x: 0.5, y: 0.35))
            // Small and faint, since the video is what to look at.
            visualizer(.line).frame(height: 64).opacity(0.4)
            HStack(alignment: .bottom, spacing: 50) {
                Text(String(placement.card.year)).font(.system(size: 190, weight: .heavy)).fixedSize()
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 40) {
                        Label(placement.correct ? "Right! \(game.currentPlayer.name) keeps the card" : "Wrong! \(game.currentPlayer.name) loses the card",
                              systemImage: placement.correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(placement.correct ? .green : .red)
                        if let naming = placement.naming { NamingMarks(naming: naming) }
                    }
                    .font(.system(size: 36, weight: .bold))
                    Text(placement.card.title).font(.system(size: 76, weight: .heavy))
                    Text(placement.card.artist).font(.system(size: 48, weight: .medium)).foregroundStyle(.white.opacity(0.8))
                }
                .lineLimit(1).minimumScaleFactor(0.5)
            }
            .shadow(color: .black.opacity(0.7), radius: 12)
            .padding(.horizontal, 80).padding(.bottom, 120)
        }
    }

    // MARK: - Cards and players

    /// The timeline, or in Pro mode what the player can choose from after a right placement.
    private func table(_ game: Game) -> some View {
        VStack(spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 24) {
                if case .naming = game.stage {
                    Text("Who is it, and what's the song?").font(.system(size: 40, weight: .heavy))
                } else {
                    Text("\(game.currentPlayer.name)'s timeline").font(.system(size: 40, weight: .heavy))
                    if case .result(let placement) = game.stage, let naming = placement.naming {
                        NamingMarks(naming: naming).font(.system(size: 34))
                    }
                    if game.stage == .placing {
                        Text("Where does this song belong?").font(.system(size: 32, weight: .medium)).foregroundStyle(.secondary)
                    }
                }
            }
            .lineLimit(1)
            Group {
                if case .naming(_, let choices) = game.stage {
                    VStack(spacing: 16) {
                        options("Artist", choices.artists, selected: model.pick.artist)
                        options("Title", choices.titles, selected: model.pick.title)
                    }
                } else {
                    timeline(game)
                }
            }
            .frame(height: 190)
        }
        .animation(.easeOut(duration: 0.2), value: model.pick)
    }

    private func options(_ heading: LocalizedStringKey, _ choices: [String], selected: String?) -> some View {
        HStack(spacing: 20) {
            Text(heading).font(.system(size: 34, weight: .bold)).foregroundStyle(.secondary).frame(width: 120, alignment: .leading)
            ForEach(choices, id: \.self) { choice in
                Text(choice).font(.system(size: 36, weight: .bold)).lineLimit(2).minimumScaleFactor(0.6)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity).frame(height: 87)
                    .background(choice == selected ? Self.selection : .white.opacity(0.12), in: RoundedRectangle(cornerRadius: 22))
            }
        }
    }

    private static let selection = Color(red: 0.49, green: 0.36, blue: 1)

    /// The cards from oldest to newest, with the places to choose between while the player is choosing.
    private func timeline(_ game: Game) -> some View {
        let cards = game.currentPlayer.cards
        let oneRow = cards.count <= 6
        let half = oneRow ? cards.count : (cards.count + 1) / 2
        return VStack(spacing: 14) {
            row(game, 0..<half, oneRow: oneRow)
            if !oneRow { row(game, half..<cards.count, oneRow: false) }
        }
    }

    private func row(_ game: Game, _ positions: Range<Int>, oneRow: Bool) -> some View {
        let cards = game.currentPlayer.cards
        let isChoosing = game.stage == .placing
        var newCard: Card?
        if case .result(let placement) = game.stage, placement.correct { newCard = placement.card }
        return HStack(spacing: 10) {
            ForEach(positions, id: \.self) { position in
                if isChoosing { gap(position, cards, oneRow: oneRow) }
                card(cards[position], isNew: cards[position] == newCard, oneRow: oneRow)
            }
            if isChoosing, positions.upperBound == cards.count { gap(cards.count, cards, oneRow: oneRow) }
        }
        .frame(maxWidth: .infinity)
    }

    private func card(_ card: Card, isNew: Bool, oneRow: Bool) -> some View {
        VStack(spacing: 2) {
            Text(String(card.year)).font(.system(size: oneRow ? 58 : 36, weight: .heavy)).minimumScaleFactor(0.6)
            Text(card.title).font(.system(size: oneRow ? 26 : 20, weight: .semibold))
            if oneRow { Text(card.artist).font(.system(size: 22)).foregroundStyle(.secondary) }
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(maxWidth: oneRow ? 420 : .infinity).frame(height: oneRow ? 180 : 86)
        .background(.white.opacity(isNew ? 0.24 : 0.10), in: RoundedRectangle(cornerRadius: 22))
        .overlay { if isNew { RoundedRectangle(cornerRadius: 22).strokeBorder(.green, lineWidth: 4) } }
    }

    private func gap(_ position: Int, _ cards: [Card], oneRow: Bool) -> some View {
        let isSelected = model.pick.position == position
        let shape = RoundedRectangle(cornerRadius: 18)
        let label = position == 0 ? String(localized: "Before \(String(cards[0].year))").replacing(" ", with: "\n")
            : position == cards.count ? String(localized: "After \(String(cards[position - 1].year))").replacing(" ", with: "\n")
            : "\(cards[position - 1].year) –\n\(cards[position].year)"
        return Text(label).font(.system(size: oneRow ? 26 : 20, weight: .semibold)).multilineTextAlignment(.center)
            .minimumScaleFactor(0.7)
            .foregroundStyle(isSelected ? .white : Color(red: 0.80, green: 0.75, blue: 1))
            .padding(.horizontal, 4)
            .frame(width: oneRow ? 108 : 78, height: oneRow ? 180 : 86)
            .background(isSelected ? Self.selection : .clear, in: shape)
            .overlay { shape.strokeBorder(Color(red: 0.63, green: 0.55, blue: 1), style: .init(lineWidth: 3, dash: isSelected ? [] : [10, 8])) }
    }

    private func standings(_ game: Game, _ players: [Game.Player], highlighted: [String]) -> some View {
        VStack(spacing: 12) {
            ForEach(players) { player in
                let isHighlighted = highlighted.contains(player.id)
                HStack(spacing: 20) {
                    Text(player.name).lineLimit(1).opacity(model.isConnected(player.id) ? 1 : 0.4)
                    Spacer()
                    if game.isPro {
                        Label(String(player.tokens), systemImage: "circle.circle.fill").foregroundStyle(.yellow)
                    }
                    Text(String(player.cards.count)).monospacedDigit().frame(minWidth: 50, alignment: .trailing)
                }
                .font(.system(size: 38, weight: isHighlighted ? .heavy : .medium))
                .padding(.horizontal, 26).frame(height: 72)
                .background(.white.opacity(isHighlighted ? 0.20 : 0.07), in: RoundedRectangle(cornerRadius: 20))
            }
        }
    }

    // MARK: - Finished

    private func finished(_ game: Game, _ winners: [String]) -> some View {
        ZStack {
            if model.winnerIsRevealed {
                TVWinner(text: game.winnerText(winners)) {
                    standings(game, game.players.sorted { $0.cards.count > $1.cards.count }, highlighted: winners)
                }
            } else {
                visualizer(.line).opacity(0.7).frame(height: 420).frame(maxHeight: .infinity, alignment: .bottom)
                TVDrumRoll(names: game.players.map(\.name), hue: hue)
            }
        }
    }
}

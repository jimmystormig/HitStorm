import SwiftUI

/// Builds up the suspense while the drums roll. The names flash by until the winner is revealed.
struct TVDrumRoll: View {
    let names: [String]
    let hue: Double

    var body: some View {
        TimelineView(.animation) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                Canvas { context, size in drawSpotlights(context, size, time) }.blur(radius: 30)
                VStack(spacing: 40) {
                    Text("And the winner is…").font(.system(size: 84, weight: .bold)).foregroundStyle(.white.opacity(0.85))
                    Text(names[Int(time / 0.11) % names.count])
                        .font(.system(size: 190, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.4)
                        .scaleEffect(1 + 0.03 * sin(time * 24))
                        .frame(width: 1500, height: 240)
                }
            }
        }
    }

    private func drawSpotlights(_ context: GraphicsContext, _ size: CGSize, _ time: Double) {
        var context = context
        context.blendMode = .plusLighter
        for index in 0..<4 {
            let phase = Double(index) * 1.7
            let top = CGPoint(x: size.width * (0.14 + 0.24 * Double(index)), y: -60)
            let x = size.width * (0.5 + 0.42 * sin(time * 1.7 + phase))
            var beam = Path()
            beam.move(to: top)
            beam.addLine(to: CGPoint(x: x - 190, y: size.height + 80))
            beam.addLine(to: CGPoint(x: x + 190, y: size.height + 80))
            beam.closeSubpath()
            let color = Color(hue: (hue + Double(index) * 0.09).truncatingRemainder(dividingBy: 1), saturation: 0.55, brightness: 1)
            context.fill(beam, with: .radialGradient(.fading(color.opacity(0.42)), center: top, startRadius: 0, endRadius: size.height * 1.15))
        }
    }
}

/// The trophy lands with a flash, rays and confetti, and then the standings slide in.
struct TVWinner<Standings: View>: View {
    let text: String
    @ViewBuilder let standings: Standings
    @State private var hasLanded = false
    @State private var showsStandings = false
    @State private var start = Date.now
    @State private var confetti = Confetti()

    var body: some View {
        ZStack {
            HStack(spacing: 100) {
                VStack(spacing: 40) {
                    trophy
                    Text(text).font(.system(size: 110, weight: .heavy)).lineLimit(3).minimumScaleFactor(0.4)
                        .multilineTextAlignment(.center)
                        .scaleEffect(hasLanded ? 1 : 3).opacity(hasLanded ? 1 : 0)
                }
                .frame(width: showsStandings ? 960 : 1500, height: 800)
                if showsStandings {
                    standings.frame(width: 620).transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            TimelineView(.animation) { timeline in
                let time = timeline.date.timeIntervalSince(start)
                ZStack {
                    Canvas { context, size in confetti.draw(context, size, time) }
                    Color.white.opacity(0.85 * exp(-max(time, 0) * 5))
                }
            }
        }
        .task {
            start = .now
            withAnimation(.spring(duration: 0.8, bounce: 0.5)) { hasLanded = true }
            try? await Task.sleep(for: .seconds(4))
            withAnimation(.spring(duration: 0.9, bounce: 0.25)) { showsStandings = true }
        }
    }

    private var trophy: some View {
        TimelineView(.animation) { timeline in
            let time = timeline.date.timeIntervalSince(start)
            Image(systemName: "trophy.fill").font(.system(size: 320))
                .foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.93, blue: 0.5), .yellow, .orange], startPoint: .top, endPoint: .bottom))
                .shadow(color: .yellow.opacity(0.6), radius: 50)
                .rotationEffect(.degrees(5 * sin(time * 2.6)))
                .offset(y: -12 * abs(sin(time * 2.6)))
                .background { rays(time) }
        }
        .scaleEffect(hasLanded ? 1 : 0.05)
        .rotationEffect(.degrees(hasLanded ? 0 : -200))
        .frame(height: 380)
    }

    private func rays(_ time: Double) -> some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2), radius = size.width / 2, count = 14
            var path = Path()
            for ray in 0..<count {
                let angle = Double(ray) / Double(count) * 2 * .pi + time * 0.25
                path.move(to: center)
                path.addArc(center: center, radius: radius, startAngle: .radians(angle), endAngle: .radians(angle + .pi / Double(count)), clockwise: false)
                path.closeSubpath()
            }
            context.fill(path, with: .radialGradient(.fading(.yellow.opacity(0.4)), center: center, startRadius: 0, endRadius: radius))
        }
        .blur(radius: 10)
        .frame(width: 1500, height: 1500)
    }
}

/// Shot up from both corners a few times, and then falling slowly for as long as it is shown.
private struct Confetti {
    private struct Piece {
        let start: Double, fromLeft: Bool, speed: CGSize, fall: Double, size: CGSize, spin: Double, sway: Double, hue: Double
        let rainX: Double
    }
    private let burst = (0..<480).map { index in Self.piece(start: [0, 0.9, 2.1][index % 3] + .random(in: 0...0.15)) }
    private let rain = (0..<140).map { _ in Self.piece(start: .random(in: 1.5...10)) }

    private static func piece(start: Double) -> Piece {
        Piece(start: start, fromLeft: .random(), speed: CGSize(width: .random(in: 200...2600), height: .random(in: 1500...4200)),
              fall: .random(in: 130...260), size: CGSize(width: .random(in: 20...36), height: .random(in: 14...22)),
              spin: .random(in: 3...9), sway: .random(in: 0...(2 * .pi)), hue: .random(in: 0...1), rainX: .random(in: 0...1))
    }

    func draw(_ context: GraphicsContext, _ size: CGSize, _ time: Double) {
        for piece in burst where time > piece.start {
            let age = time - piece.start
            let slowed = (1 - exp(-2.2 * age)) / 2.2 // air resistance
            let x = slowed * piece.speed.width + 25 * sin(age * 2 + piece.sway)
            let y = size.height + 20 - slowed * piece.speed.height + piece.fall * age * min(age, 1.5)
            if y < size.height + 40 { draw(piece, context, CGPoint(x: piece.fromLeft ? x : size.width - x, y: y), age) }
        }
        for piece in rain where time > piece.start {
            let age = time - piece.start
            let y = (age * piece.fall).truncatingRemainder(dividingBy: size.height + 60) - 30
            draw(piece, context, CGPoint(x: piece.rainX * size.width + 40 * sin(age * 1.5 + piece.sway), y: y), age)
        }
    }

    private func draw(_ piece: Piece, _ context: GraphicsContext, _ position: CGPoint, _ age: Double) {
        var context = context
        context.translateBy(x: position.x, y: position.y)
        context.rotate(by: .radians(piece.sway + age * piece.spin * 0.4))
        context.scaleBy(x: 1, y: cos(age * piece.spin)) // flutters
        context.fill(Path(CGRect(x: -piece.size.width / 2, y: -piece.size.height / 2, width: piece.size.width, height: piece.size.height)),
                     with: .color(Color(hue: piece.hue, saturation: 0.75, brightness: 1)))
    }
}

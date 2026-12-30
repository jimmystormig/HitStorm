import AVFoundation
import SwiftUI

/// Moves with the music.
struct Visualizer: View {
    enum Style {
        /// Bars around a circle, with room for text in the middle.
        case ring
        /// Bars along the bottom edge.
        case line
    }

    let style: Style
    let hue: Double
    /// The current level of each band, or `nil` when nothing is playing.
    let levels: () -> [Float]?
    @State private var motion = Motion()

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                motion.update(at: timeline.date, levels: levels())
                switch style {
                case .ring: drawRing(context, size)
                case .line: drawLine(context, size)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func color(_ shift: Double, _ brightness: Double = 1) -> Color {
        Color(hue: (hue + shift).truncatingRemainder(dividingBy: 1), saturation: 0.75, brightness: brightness)
    }

    /// Goes through the hues in small steps, since mixing colours that are far apart gives visible edges.
    private func hues(_ shift: (Double) -> Double) -> Gradient {
        Gradient(colors: (0...32).map { color(shift(Double($0) / 32)) })
    }

    private func drawRing(_ context: GraphicsContext, _ size: CGSize) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let full = min(size.width, size.height) / 2
        let bass = motion.bass
        let radius = full * (0.54 + 0.03 * bass)
        let reach = full * 0.38
        let count = motion.levels.count
        var context = context
        context.blendMode = .plusLighter

        func point(_ angle: Double, _ distance: Double) -> CGPoint {
            CGPoint(x: center.x + sin(angle) * distance, y: center.y + cos(angle) * distance)
        }
        func circle(_ radius: Double) -> Path {
            Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        }

        // A light behind everything that pulses with the bass.
        context.fill(circle(full), with: .radialGradient(
            .fading(color(0.04).opacity(0.30 + 0.36 * bass)), center: center, startRadius: 0, endRadius: full))

        // Two soft shapes that turn slowly in opposite directions.
        var soft = context
        soft.addFilter(.blur(radius: 20))
        soft.opacity = 0.24
        for (direction, shift, strength) in [(1.0, 0.0, 0.55), (-1.0, 0.16, 0.40)] {
            var shape = Path()
            let steps = 120
            for step in 0..<steps {
                let part = Double(step) / Double(steps)
                // From bass to treble and back, so that the ends meet.
                let level = motion.smooth(at: abs(part * 2 - 1))
                let p = point(part * 2 * .pi + direction * motion.time * 0.12, radius + reach * level * strength)
                step == 0 ? shape.move(to: p) : shape.addLine(to: p)
            }
            shape.closeSubpath()
            soft.fill(shape, with: .conicGradient(
                hues { shift + 0.32 * (0.5 - 0.5 * cos($0 * 2 * .pi)) },
                center: center, angle: .radians(motion.time * 0.2 * direction)))
        }

        // Mirrored bars, with the bass at the bottom.
        var bars = Path(), dots = Path()
        for band in 0..<count {
            let angle = (Double(band) + 0.5) / Double(count) * .pi
            for side in [angle, -angle] {
                bars.move(to: point(side, radius))
                bars.addLine(to: point(side, radius + 6 + reach * motion.levels[band]))
                let dot = point(side, radius + 22 + reach * motion.peaks[band])
                dots.addEllipse(in: CGRect(x: dot.x - 3, y: dot.y - 3, width: 6, height: 6))
            }
        }
        let shading = GraphicsContext.Shading.conicGradient(
            hues { 0.30 * (0.5 - 0.5 * cos($0 * 2 * .pi)) }, center: center, angle: .degrees(90))
        let width = radius * .pi / Double(count) * 0.52
        // Wide and faint strokes under the sharp one make it glow.
        for (extra, opacity) in [(3.4, 0.10), (2.0, 0.18), (1.0, 1.0)] {
            var layer = context
            layer.opacity = opacity
            layer.stroke(bars, with: shading, style: .init(lineWidth: width * extra, lineCap: .round))
        }
        context.fill(dots, with: .color(.white.opacity(0.75)))

        // A dark disc keeps the text readable.
        context.blendMode = .normal
        context.fill(circle(radius - 8), with: .radialGradient(
            Gradient(colors: [Color(red: 0.07, green: 0.05, blue: 0.16), Color(red: 0.04, green: 0.03, blue: 0.10)]),
            center: center, startRadius: 0, endRadius: radius))
        context.stroke(circle(radius - 8), with: .color(color(0.05).opacity(0.35 + 0.5 * bass)), lineWidth: 3)
    }

    private func drawLine(_ context: GraphicsContext, _ size: CGSize) {
        var context = context
        context.blendMode = .plusLighter
        let count = motion.levels.count * 2
        let step = size.width / Double(count)
        var bars = Path()
        for index in 0..<count {
            // The bass in the middle.
            let band = index < count / 2 ? count / 2 - 1 - index : index - count / 2
            let x = (Double(index) + 0.5) * step
            bars.move(to: CGPoint(x: x, y: size.height + step))
            bars.addLine(to: CGPoint(x: x, y: size.height - 4 - (size.height - step) * motion.levels[band]))
        }
        let shading = GraphicsContext.Shading.linearGradient(
            hues { 0.30 * (0.5 + 0.5 * cos($0 * 2 * .pi)) },
            startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
        for (extra, opacity) in [(1.7, 0.2), (1.0, 0.85)] {
            var layer = context
            layer.opacity = opacity
            layer.stroke(bars, with: shading, style: .init(lineWidth: step * 0.55 * extra, lineCap: .round))
        }
    }

    /// Smooths the levels from one picture to the next: quick up, slower down.
    private final class Motion {
        private(set) var levels = [Double](repeating: 0, count: AudioSpectrum.bandCount)
        private(set) var peaks = [Double](repeating: 0, count: AudioSpectrum.bandCount)
        private(set) var bass = 0.0
        private(set) var time = 0.0
        private var last: Date?

        func update(at date: Date, levels new: [Float]?) {
            let step = min(date.timeIntervalSince(last ?? date), 0.1)
            last = date
            time += step
            for band in levels.indices {
                // Breathes calmly when nothing is playing.
                let wave = 0.10 + 0.05 * sin(time * 1.3 + Double(band) * 0.35) + 0.03 * sin(time * 0.7 - Double(band) * 0.8)
                let target = new.map { pow(Double($0[band]), 2.4) } ?? wave
                let speed = target > levels[band] ? 28.0 : 7.0
                levels[band] += (target - levels[band]) * (1 - exp(-speed * step))
                peaks[band] = max(levels[band], peaks[band] - 0.35 * step)
            }
            bass = levels.prefix(8).reduce(0, +) / 8
        }

        /// The level at a position from 0 (bass) to 1 (treble), averaged with its neighbours.
        func smooth(at position: Double) -> Double {
            let middle = position * Double(levels.count - 1)
            var sum = 0.0, weights = 0.0
            for band in max(0, Int(middle) - 3)...min(levels.count - 1, Int(middle) + 4) {
                let weight = exp(-pow(Double(band) - middle, 2) / 4)
                sum += levels[band] * weight
                weights += weight
            }
            return sum / weights
        }
    }
}

extension Gradient {
    /// Fades out along a curve without corners. A straight fade shows a ring where it starts and ends.
    static func fading(_ color: Color) -> Gradient {
        Gradient(stops: (0...24).map {
            let x = Double($0) / 24
            return .init(color: color.opacity(1 - x * x * x * (x * (6 * x - 15) + 10)), location: x)
        })
    }
}

/// Fine noise that hides the steps between colours, which a TV otherwise shows as edges in a dark gradient.
struct Grain: View {
    private static let image: UIImage = {
        let size = 512
        // The sum of two random numbers hides the steps better than one.
        let pixels = (0..<size * size).map { _ in UInt8.random(in: 0...4) + UInt8.random(in: 0...4) }
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        return UIImage(cgImage: CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: size,
                                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: provider,
                                        decode: nil, shouldInterpolate: false, intent: .defaultIntent)!)
    }()

    var body: some View {
        Image(uiImage: Self.image).resizable(resizingMode: .tile).blendMode(.plusLighter).allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct VideoView: UIViewRepresentable {
    let player: AVPlayer

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.playerLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }
}

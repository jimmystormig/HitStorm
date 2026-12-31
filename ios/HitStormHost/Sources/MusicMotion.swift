import Foundation

/// Turns the measured levels into movement that everything on the TV shares, so that it all moves together.
final class MusicMotion {
    /// Each band from bass to treble, 0 to 1. Quick up, slower down.
    private(set) var levels: [Double]
    private(set) var peaks: [Double]
    private(set) var bass = 0.0
    /// Jumps to 1 on every beat and fades.
    private(set) var pulse = 0.0
    /// How intense the song has been in the last seconds, 0 to 1.
    private(set) var energy = 0.0
    private(set) var time = 0.0
    /// How far we have travelled. Faster in intense songs, with a push on every beat.
    private(set) var distance = 0.0
    /// The time since each of the latest beats, newest first.
    var beatAges: [Double] { beats.map { time - $0 } }

    static let maxBeats = 4
    /// Also keeps the light from flashing more than three times a second, which can be harmful to some.
    static let shortestBeat = 0.34
    private var beats: [Double] = []
    private var kick = 0.0
    private var usualKick = 0.0
    private var last: Date?

    init(bandCount: Int) {
        levels = .init(repeating: 0, count: bandCount)
        peaks = levels
    }

    /// Several views may call this for the same picture. `new` is `nil` when nothing is playing.
    func update(at date: Date, levels new: [Float]?) {
        let step = min(max(date.timeIntervalSince(last ?? date), 0), 0.1)
        guard step > 0 || last == nil else { return }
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
        pulse *= exp(-4.5 * step)
        findBeat(new, step)
        let loudness = new == nil ? 0 : min(levels.reduce(0, +) / Double(levels.count) * 2.4, 1)
        energy += (loudness - energy) * (1 - exp(-0.8 * step))
        distance += step * (0.10 + 0.45 * energy + 0.9 * pulse * energy)
        beats.removeAll { time - $0 > 3 }
    }

    /// A beat is when the lowest bands suddenly get louder than they usually are in this song.
    private func findBeat(_ new: [Float]?, _ step: Double) {
        guard let new else { return (kick, usualKick) = (0, 0) }
        let now = new.prefix(7).reduce(0) { $0 + pow(Double($1), 2.4) } / 7
        let isRising = now > kick + 0.02
        if isRising, now > usualKick * 1.2 + 0.05, time - (beats.first ?? -1) >= Self.shortestBeat {
            beats.insert(time, at: 0)
            if beats.count > Self.maxBeats { beats.removeLast() }
            pulse = 1
        }
        kick = now
        usualKick += (now - usualKick) * (1 - exp(-3 * step))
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

import XCTest

final class MusicMotionTests: XCTestCase {
    /// Plays `seconds` at 60 pictures a second and returns how many beats were found.
    private func beats(in seconds: Double, _ level: (Double) -> Float) -> Int {
        let motion = MusicMotion(bandCount: 48), start = Date(timeIntervalSince1970: 0)
        var count = 0
        for frame in 0..<Int(seconds * 60) {
            let time = Double(frame) / 60, before = motion.pulse
            motion.update(at: start + time, levels: .init(repeating: level(time), count: 48))
            if motion.pulse > before { count += 1 }
        }
        return count
    }

    private func drum(every interval: Double) -> (Double) -> Float {
        { 0.4 + 0.55 * Float(exp(-10 * $0.truncatingRemainder(dividingBy: interval))) }
    }

    func testFollowsTheDrum() {
        XCTAssertEqual(Double(beats(in: 10, drum(every: 0.5))), 20, accuracy: 1)
    }

    func testSteadySoundHasNoBeat() {
        XCTAssertLessThanOrEqual(beats(in: 10) { _ in 0.8 }, 1)
    }

    func testNeverFlashesMoreThanThreeTimesASecond() {
        XCTAssertLessThanOrEqual(beats(in: 10, drum(every: 0.12)), 30)
    }

    func testSamePictureTwiceMovesOnce() {
        let motion = MusicMotion(bandCount: 48), start = Date(timeIntervalSince1970: 0)
        motion.update(at: start, levels: nil)
        motion.update(at: start + 0.02, levels: nil)
        let time = motion.time
        motion.update(at: start + 0.02, levels: nil)
        XCTAssertEqual(motion.time, time)
    }
}

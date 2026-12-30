import CryptoKit
import Foundation

/// The page the players open in their browser. A tab can stay open while the app is updated, and would then
/// run old code against the new app, so the page carries a version that it shows when joining.
struct PlayerPage {
    let html: Data
    let version: String

    init() {
        let file = Bundle.main.url(forResource: "player", withExtension: "html")
        let source = file.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "Player page missing"
        version = SHA256.hash(data: Data(source.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        html = Data(source.replacingOccurrences(of: "{{version}}", with: version).utf8)
    }
}

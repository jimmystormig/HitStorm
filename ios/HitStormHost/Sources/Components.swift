import AVFAudio
import AVKit
import CoreImage.CIFilterBuiltins
import SwiftUI

/// Shows in Pro mode whether the artist and the title were right. Scales with the font.
struct NamingMarks: View {
    let naming: Game.Naming

    var body: some View {
        HStack(spacing: 12) {
            mark(String(localized: "Artist"), naming.artistCorrect)
            mark(String(localized: "Title"), naming.titleCorrect)
            if naming.earnedToken { Text("+1 token").foregroundStyle(.yellow) }
        }
        .fontWeight(.bold)
        .lineLimit(1)
    }

    private func mark(_ name: String, _ isRight: Bool) -> some View {
        (Text(Image(systemName: isRight ? "checkmark" : "xmark")) + Text(verbatim: " \(name)"))
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 5)
            // Dark enough for white text.
            .background(isRight ? Color(red: 0.08, green: 0.52, blue: 0.27) : Color(red: 0.80, green: 0.16, blue: 0.22), in: Capsule())
            .accessibilityLabel(isRight ? "\(name) right" : "\(name) wrong")
    }
}

struct BigButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    init(_ title: LocalizedStringKey, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) { Text(title).bold().frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
    }
}

extension Color {
    /// The background, and the violet that the TV starts in. White text is readable on both.
    static let stage = Color(red: 0.06, green: 0.05, blue: 0.12)
    static let accent = Color(red: 0.47, green: 0.32, blue: 0.95)
}

extension View {
    func panel() -> some View {
        frame(maxWidth: .infinity).padding().background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 18))
    }
}

/// The QR code and address that guests use to join.
struct JoinCode: View {
    let url: String?

    var body: some View {
        VStack(spacing: 10) {
            if let url {
                QRCode(text: url).frame(width: 170, height: 170).accessibilityLabel("QR code to join")
                Text(url).font(.headline.monospaced()).textSelection(.enabled)
                Text("Scan to join on the same Wi-Fi").font(.subheadline).foregroundStyle(.secondary)
            } else {
                Label("Connect to Wi-Fi to let players join", systemImage: "wifi.slash")
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct QRCode: View {
    let text: String

    var body: some View {
        GeometryReader { geometry in
            if let image = Self.image(for: text) {
                Image(uiImage: image).interpolation(.none).resizable()
                    .padding(geometry.size.width * 0.06)
                    .background(.white, in: RoundedRectangle(cornerRadius: geometry.size.width * 0.07))
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private static func image(for text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}

struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        return view
    }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

/// Where the music is heard, with a button to change it.
struct SoundOutput: View {
    @State private var name = Self.current

    var body: some View {
        HStack(spacing: 12) {
            StatusRow(icon: "hifispeaker.fill", title: name,
                      help: "For sound only, tap the AirPlay button and choose a speaker or receiver.")
            RoutePicker().frame(width: 44, height: 44).background(.white.opacity(0.1), in: Circle())
                .accessibilityLabel("Choose speaker")
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: DispatchQueue.main)) { _ in
            name = Self.current
        }
    }

    private static var current: String {
        guard let output = AVAudioSession.sharedInstance().currentRoute.outputs.first,
              output.portType != .builtInSpeaker else { return String(localized: "Sound on this iPhone") }
        return String(localized: "Sound on \(output.portName)")
    }
}

/// The two ways to use AirPlay: everything on a TV, or only the sound on a receiver.
struct TVAndSound: View {
    @ObservedObject var model: HostModel

    var body: some View {
        VStack(spacing: 14) {
            StatusRow(icon: "tv.fill",
                      title: model.isOnTV ? String(localized: "Showing on the TV") : String(localized: "Not on a TV"),
                      help: model.isOnTV ? nil : "For picture and sound, open Control Center, tap Screen Mirroring and choose your Apple TV.",
                      isActive: model.isOnTV)
            Divider()
            SoundOutput()
        }
        .panel()
    }
}

private struct StatusRow: View {
    let icon: String
    let title: String
    let help: LocalizedStringKey?
    var isActive = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: icon).frame(width: 26).foregroundStyle(isActive ? .green : .secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                if let help { Text(help).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

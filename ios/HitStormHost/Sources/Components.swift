import AVFAudio
import AVKit
import CoreImage.CIFilterBuiltins
import SwiftUI

struct BigButton: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) { Text(title).bold().frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
    }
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
        HStack {
            Label(name, systemImage: "hifispeaker.fill").lineLimit(1)
            Spacer()
            RoutePicker().frame(width: 44, height: 44).accessibilityLabel("Choose speaker")
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: DispatchQueue.main)) { _ in
            name = Self.current
        }
    }

    private static var current: String {
        guard let output = AVAudioSession.sharedInstance().currentRoute.outputs.first,
              output.portType != .builtInSpeaker else { return "Sound on this iPhone" }
        return "Sound on \(output.portName)"
    }
}

/// The two ways to use AirPlay: everything on a TV, or only the sound on a receiver.
struct TVAndSound: View {
    @ObservedObject var model: HostModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(model.isOnTV ? "Showing on the TV" : "Not on a TV", systemImage: "tv.fill")
                .foregroundStyle(model.isOnTV ? .green : .primary)
            if !model.isOnTV {
                Text("For picture and sound, open Control Center, tap Screen Mirroring and choose your Apple TV.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            SoundOutput()
            Text("For sound only, tap the AirPlay button and choose a speaker or receiver.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .panel()
    }
}

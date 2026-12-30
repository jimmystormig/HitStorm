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
                if let image = Self.qrCode(for: url) {
                    Image(uiImage: image).interpolation(.none).resizable()
                        .padding(10).background(.white, in: RoundedRectangle(cornerRadius: 12))
                        .frame(width: 170, height: 170)
                        .accessibilityLabel("QR code to join")
                }
                Text(url).font(.headline.monospaced()).textSelection(.enabled)
                Text("Scan to join on the same Wi-Fi").font(.subheadline).foregroundStyle(.secondary)
            } else {
                Label("Connect to Wi-Fi to let players join", systemImage: "wifi.slash")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private static func qrCode(for text: String) -> UIImage? {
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

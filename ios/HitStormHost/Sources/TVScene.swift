import SwiftUI

/// Shows `TVView` on a TV, over AirPlay screen mirroring or a cable, while the iPhone keeps its own screen.
final class TVSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = UIHostingController(rootView: TVView(model: .shared))
        window.isHidden = false
        self.window = window
        HostModel.shared.isOnTV = true
        print("[tv] connected")
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        window = nil
        HostModel.shared.isOnTV = false
        print("[tv] disconnected")
    }
}

/// From iOS 27, a view controller on the iPhone has to offer the content.
/// Before that, the system asks for the scene that Info.plist declares.
struct TVOffer: UIViewControllerRepresentable {
    final class Controller: UIViewController {
        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
            if #available(iOS 27, *) {
                let configuration = UISceneConfiguration(name: nil, sessionRole: .windowExternalDisplayNonInteractive)
                configuration.delegateClass = TVSceneDelegate.self
                _ = registerSceneAccessory(.externalNonInteractive(sceneConfiguration: configuration))
            }
        }
    }

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}
}

import SwiftUI

@main
struct HitStormHostApp: App {
    @ObservedObject private var model = HostModel.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            HostView(model: model)
                .preferredColorScheme(.dark)
                .background(TVOffer())
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .active { model.becameActive() }
                    if phase == .background { model.enteredBackground() }
                }
        }
    }
}

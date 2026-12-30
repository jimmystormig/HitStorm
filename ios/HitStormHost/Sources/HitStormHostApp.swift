import SwiftUI

@main
struct HitStormHostApp: App {
    @StateObject private var model = HostModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            HostView(model: model)
                .preferredColorScheme(.dark)
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .active { model.becameActive() }
                    if phase == .background { model.enteredBackground() }
                }
        }
    }
}

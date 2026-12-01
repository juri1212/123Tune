import SwiftUI

@main
struct TuneDashApp: App {
    @State private var model = DashboardModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            DashboardView()
                .environment(model)
                .preferredColorScheme(.dark)
                .tint(Vintage.ivory)
        }
        .onChange(of: scenePhase) {
            // iOS pauses Bluetooth callbacks in the background, so note when that happens.
            DebugLog.log(.app, "App is \(scenePhase)")
        }
    }
}

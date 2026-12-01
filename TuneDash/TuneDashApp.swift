import SwiftUI

@main
struct TuneDashApp: App {
    @State private var model = DashboardModel()
    @State private var navigation = NavigationModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            DashboardView()
                .environment(model)
                .environment(navigation)
                .preferredColorScheme(.dark)
                .tint(Vintage.ivory)
        }
        .onChange(of: scenePhase) {
            // iOS pauses Bluetooth callbacks in the background, so note when that happens.
            DebugLog.log(.app, "App is \(scenePhase)")
        }
    }
}

import SwiftUI

@main
struct TuneDashApp: App {
    @State private var model: DashboardModel
    @AppStorage(DashLook.storageKey) private var look = DashLook.british
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Reconnect before the first frame, so the launch screen opens on
        // "Connecting to …" rather than on "No unit chosen".
        let model = DashboardModel()
        model.start()
        #if DEBUG
        if DebugStart.demo { model.startDemo() }
        #endif
        _model = State(initialValue: model)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(\.dashLook, look)
                .preferredColorScheme(.dark)
                .tint(Vintage.ivory)
        }
        .onChange(of: scenePhase) {
            // iOS pauses Bluetooth callbacks in the background, so note when that happens.
            DebugLog.log(.app, "App is \(scenePhase)")
            if scenePhase == .active { model.expirePeak() }
        }
    }
}

/// The launch screen until TuneDash is connected or the user moves on, then the
/// dashboard. Connecting has already started behind the launch screen.
struct RootView: View {
    @Environment(DashboardModel.self) private var model
    #if DEBUG
    @State private var showingLaunch = !DebugStart.skipsLaunchScreen
    #else
    @State private var showingLaunch = true
    #endif

    var body: some View {
        ZStack {
            if showingLaunch {
                LaunchView {
                    withAnimation(.easeInOut(duration: 0.45)) { showingLaunch = false }
                }
                // Fades out over the dashboard.
                .transition(.opacity)
                .zIndex(1)
            } else {
                DashboardView()
                    .transition(.identity)
            }
        }
        .onChange(of: model.keepsScreenOn, initial: true) {
            // Keep the screen on while it works as a dash display or records a drive.
            UIApplication.shared.isIdleTimerDisabled = model.keepsScreenOn
        }
        #if DEBUG
        .onAppear { DebugStart.rotate() }
        #endif
    }
}

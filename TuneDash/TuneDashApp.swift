import SwiftUI

@main
struct TuneDashApp: App {
    @State private var model = DashboardModel()

    var body: some Scene {
        WindowGroup {
            DashboardView()
                .environment(model)
                .preferredColorScheme(.dark)
                .tint(.orange)
        }
    }
}

import SwiftUI

/// The style every instrument is drawn in, on the dashboard and in replays.
enum DashLook: String, CaseIterable, Identifiable {
    /// 1950s British chronometric instruments: wide chrome bezels, charcoal faces,
    /// squared off-white numerals and a cream centre disc.
    case british
    /// German instruments of the same years: matt black faces in thin chrome rings, pale
    /// green figures and white needles.
    case german

    /// UserDefaults key.
    static let storageKey = "dashboard.look"

    var id: Self { self }

    var title: String {
        switch self {
        case .british: "British"
        case .german: "German"
        }
    }

    var detail: String {
        switch self {
        case .british: "Chrome bezels, cream centre discs"
        case .german: "Green figures on black"
        }
    }
}

extension EnvironmentValues {
    /// Set once at the root from the user's choice.
    @Entry var dashLook = DashLook.british
}

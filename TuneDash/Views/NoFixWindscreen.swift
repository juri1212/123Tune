import SwiftUI

/// The windscreen of a replay recorded without any GPS fix: no map, only a note
/// that the gauges below still play the ignition's readings.
struct NoFixWindscreen: View {
    var hasIgnition = true

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.10, green: 0.11, blue: 0.13), Color(red: 0.04, green: 0.04, blue: 0.05)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea(edges: [.top, .horizontal])
            VStack(spacing: 8) {
                Image(systemName: "location.slash.fill")
                    .font(.title2)
                    .foregroundStyle(Vintage.amber)
                Text("No GPS on this drive")
                    .font(Vintage.font(.headline, size: 17))
                    .foregroundStyle(Vintage.ivory)
                Text(hasIgnition
                     ? "There's no track to show. The gauges play the ignition's readings."
                     : "There's no track and no ignition data to show.")
                    .font(Vintage.font(.footnote, size: 13))
                    .foregroundStyle(Vintage.ivory.opacity(0.6))
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 32)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Over the replay's map where the recording had no GPS fix, as in a tunnel:
/// the marker waits where the fix was lost while the gauges play on.
struct NoFixBadge: View {
    var body: some View {
        Label("No GPS here", systemImage: "location.slash.fill")
            .font(Vintage.font(.footnote, size: 13))
            .foregroundStyle(Vintage.amber)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(.black.opacity(0.65)))
            .trimPlate(Capsule(), lineWidth: 1.5)
            .padding(.top, 10)
            .accessibilityLabel("No GPS fix at this point of the drive")
    }
}

#Preview {
    VStack(spacing: 0) {
        NoFixWindscreen()
        Color.gray.overlay(alignment: .top) { NoFixBadge() }
    }
    .preferredColorScheme(.dark)
}

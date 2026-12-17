import MapKit
import SwiftUI
import TuneDashCore

/// Pick a destination, or manage the active route. The dashboard opens it with the
/// arrow button, or a tap on the next turn.
struct NavigationSheet: View {
    @Environment(DashboardModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var search = PlaceSearch()
    @State private var query = ""

    private var navigation: NavigationModel { model.navigation }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            List {
                if trimmedQuery.isEmpty {
                    if navigation.isActive { routeSections }
                    if navigation.access == .denied || navigation.access == .approximate {
                        permissionSection
                    }
                } else {
                    ForEach(search.results, id: \.self) { completion in
                        Button {
                            navigation.navigate(to: completion)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(completion.title)
                                    .foregroundStyle(.primary)
                                if !completion.subtitle.isEmpty {
                                    Text(completion.subtitle)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .overlay { emptyState }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search for a place or address")
            .autocorrectionDisabled()
            .navigationTitle("Navigation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onChange(of: query) {
                search.update(query, near: navigation.location)
            }
            .onAppear {
                navigation.prepareSearch()
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if trimmedQuery.isEmpty, !navigation.isActive {
            ContentUnavailableView {
                Label("Where to?", systemImage: "arrow.triangle.turn.up.right.diamond")
            } description: {
                Text("Search for a destination, and the next turn shows at the top of the dashboard. Routes come from Apple Maps. Set the destination before you drive.")
            }
        } else if !trimmedQuery.isEmpty, search.results.isEmpty, search.answeredQuery == trimmedQuery {
            ContentUnavailableView.search(text: trimmedQuery)
        }
    }

    @ViewBuilder
    private var routeSections: some View {
        Section("Route") {
            VStack(alignment: .leading, spacing: 4) {
                Text(navigation.destinationName ?? "Destination")
                    .font(.headline)
                Text(routeStatus)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
            Button("End route", role: .destructive) {
                navigation.stop()
                dismiss()
            }
        }

        if let destination = navigation.destination, navigation.phase != .arrived {
            Section {
                Button {
                    _ = destination.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
                } label: {
                    Label("Open in Apple Maps", systemImage: "map")
                }
                Button {
                    openURL(Self.googleMapsURL(to: destination))
                } label: {
                    Label("Open in Google Maps", systemImage: "arrow.up.forward.app")
                }
            } header: {
                Text("Spoken directions")
            } footer: {
                Text("Start the same destination in Apple Maps or Google Maps to hear the directions, then switch back to TuneDash. Their route can differ from the one shown here.")
            }
        }
    }

    /// As in Settings: what's off, and the way to turn it on.
    private var permissionSection: some View {
        Section {
            HStack {
                Label(
                    navigation.access == .denied ? "Location access is off" : "Precise location is off",
                    systemImage: "location.slash"
                )
                Spacer()
                Button("Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.borderless)
            }
        } footer: {
            Text("TuneDash needs your precise location to follow a route.")
        }
    }

    private var routeStatus: String {
        switch navigation.phase {
        case .guiding, .rerouting:
            guard let guidance = navigation.guidance else { return "On the way" }
            let arrival = Date.now.addingTimeInterval(guidance.remainingTime).formatted(.dateTime.hour().minute())
            return "\(RoadDistance.format(guidance.remainingDistance)) to go · arrival \(arrival)"
        case .locating: return "Finding your location…"
        case .routing: return "Finding a route…"
        case .arrived: return "Arrived"
        case .failed(let message): return message
        case .idle: return ""
        }
    }

    /// Google's cross-platform directions link: it opens the Google Maps app
    /// if it's installed, otherwise the website.
    private static func googleMapsURL(to destination: MKMapItem) -> URL {
        let coordinate = NavigationModel.location(of: destination).coordinate
        var components = URLComponents(string: "https://www.google.com/maps/dir/")!
        components.queryItems = [
            URLQueryItem(name: "api", value: "1"),
            URLQueryItem(name: "destination", value: String(format: "%.6f,%.6f", coordinate.latitude, coordinate.longitude)),
            URLQueryItem(name: "travelmode", value: "driving"),
            URLQueryItem(name: "dir_action", value: "navigate"),
        ]
        return components.url!
    }
}

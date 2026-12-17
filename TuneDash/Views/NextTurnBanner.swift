import SwiftUI
import TuneDashCore

/// The next turn, under the dashboard's status while a route is active: the turn arrow, the
/// distance to the turn, Apple's instruction, and the arrival time and distance left.
///
/// A black plate like the drive tile's. The arrow sits on a cream enamel tile in the
/// British look and glows in the dials' green in the German one. The plate keeps its
/// height whatever it shows, so the gauges below never jump as instructions come and go.
struct NextTurnBanner: View {
    let phase: NavigationModel.Phase
    let guidance: NavigationModel.Guidance?
    let destinationName: String?
    /// Opens the navigation sheet.
    var onOpen: () -> Void
    /// Takes a finished or failed route off the dashboard.
    var onClose: () -> Void
    @Environment(\.dashLook) private var look

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                glyph
                    .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    headline
                    Text(detail)
                        .font(Vintage.font(.footnote, size: 13))
                        .foregroundStyle(Vintage.ivory.opacity(0.8))
                        .lineLimit(2, reservesSpace: true)
                        .minimumScaleFactor(0.85)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(.rect)
            .onTapGesture(perform: onOpen)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Opens navigation")
            .accessibilityAction { onOpen() }

            if closable { closeButton }
        }
        .padding(.vertical, 10)
        .padding(.leading, 10)
        .padding(.trailing, closable ? 4 : 14)
        .trimPlate(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var isGuiding: Bool {
        phase == .guiding && guidance != nil
    }

    /// The arrow, or the arrival flag, on a lit tile; anything else on a dark one.
    private var isLit: Bool {
        isGuiding || phase == .arrived
    }

    private var closable: Bool {
        switch phase {
        case .arrived, .failed: true
        default: false
        }
    }

    // MARK: Glyph

    private var glyph: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return symbol
            .foregroundStyle(symbolColor)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { tileFace(shape) }
            .overlay(shape.strokeBorder(look == .german ? Vintage.chromeTrim : Vintage.trim, lineWidth: 1.5))
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var symbol: some View {
        switch phase {
        case .guiding:
            if let guidance {
                ManeuverGlyph(maneuver: guidance.maneuver)
                    .padding(5)
            } else {
                spinner
            }
        case .locating, .routing, .idle:
            spinner
        case .rerouting:
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.title2.weight(.semibold))
        case .arrived:
            Image(systemName: "flag.checkered")
                .font(.title2.weight(.semibold))
        case .failed:
            Image(systemName: "exclamationmark.triangle")
                .font(.title2.weight(.semibold))
        }
    }

    private var spinner: some View {
        ProgressView()
            .tint(Vintage.ivory)
    }

    private var symbolColor: Color {
        if case .failed = phase { return Vintage.amber }
        guard isLit else { return Vintage.ivory.opacity(0.75) }
        return look == .german ? German.green : Vintage.ink
    }

    @ViewBuilder
    private func tileFace(_ shape: RoundedRectangle) -> some View {
        if isLit, look == .british {
            // Cream enamel, as the prominent buttons.
            shape.fill(LinearGradient(colors: [Vintage.cream(1), Vintage.cream(0.62)], startPoint: .top, endPoint: .bottom))
        } else {
            shape.fill(LinearGradient(colors: [Color(white: 0.11), Color(white: 0.04)], startPoint: .top, endPoint: .bottom))
                .shadow(color: isLit ? German.green.opacity(0.25) : .clear, radius: 6)
        }
    }

    // MARK: Text

    /// The distance to the turn with the arrival time and distance left, or what's going
    /// on. As tall as the distance either way.
    private var headline: some View {
        ZStack(alignment: .leading) {
            Text(verbatim: "0")
                .font(Self.distanceFont)
                .hidden()
            if isGuiding, let guidance {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(RoadDistance.format(guidance.distance))
                        .font(Self.distanceFont)
                        .monospacedDigit()
                        .foregroundStyle(Vintage.ivory)
                        .contentTransition(.numericText())
                        .animation(.easeOut(duration: 0.2), value: guidance.distance)
                    Spacer(minLength: 4)
                    Text("\(Date.now.addingTimeInterval(guidance.remainingTime), format: .dateTime.hour().minute()) · \(RoadDistance.format(guidance.remainingDistance))")
                        .font(Vintage.font(.caption, size: 12))
                        .monospacedDigit()
                        .foregroundStyle(Vintage.ivory.opacity(0.6))
                        .accessibilityLabel("Arrival \(Date.now.addingTimeInterval(guidance.remainingTime), format: .dateTime.hour().minute()), \(RoadDistance.format(guidance.remainingDistance)) to go")
                }
                .lineLimit(1)
            } else {
                Text(title)
                    .font(Vintage.font(.headline, size: 17))
                    .foregroundStyle(Vintage.ivory)
                    .lineLimit(1)
            }
        }
    }

    private static let distanceFont = Vintage.font(.title2, size: 26)

    private var title: String {
        switch phase {
        case .idle, .guiding: "Navigation"
        case .locating: "Finding your location…"
        case .routing: "Finding a route…"
        case .rerouting: "New route…"
        case .arrived: "You've arrived"
        case .failed: "No route"
        }
    }

    private var detail: String {
        switch phase {
        case .guiding:
            guard let guidance else { return destinationName ?? "" }
            if !guidance.instructions.isEmpty { return guidance.instructions }
            return guidance.maneuver == .arrive ? "Arrive at \(destinationName ?? "the destination")" : "Follow the route"
        case .failed(let message):
            return message
        case .arrived:
            return destinationName ?? ""
        default:
            return destinationName.map { "To \($0)" } ?? ""
        }
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.footnote.weight(.bold))
                .foregroundStyle(Vintage.ivory)
                .frame(width: 32, height: 32)
                .trimPlate(Circle(), lineWidth: 2)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(phase == .arrived ? "Done" : "Close")
        .accessibilityHint("Takes the route off the dashboard")
    }
}

#if DEBUG
private struct BannerStates: View {
    var body: some View {
        let guidance = NavigationModel.Guidance.sample
        let museum = "Mercedes-Benz Museum"
        ScrollView {
            VStack(spacing: 12) {
                NextTurnBanner(phase: .guiding, guidance: guidance, destinationName: museum, onOpen: {}, onClose: {})
                NextTurnBanner(
                    phase: .guiding,
                    guidance: .init(maneuver: .roundabout(81), instructions: "At the roundabout, take the first exit onto Mercedes-Jellinek-Straße towards Daimler and Mercedes-Benz-Besucher Werk", distance: 1_440, remainingDistance: 9_320, remainingTime: 1_700),
                    destinationName: museum, onOpen: {}, onClose: {}
                )
                NextTurnBanner(phase: .guiding, guidance: .init(maneuver: .arrive, instructions: "The destination is on your right", distance: 60, remainingDistance: 60, remainingTime: 10), destinationName: museum, onOpen: {}, onClose: {})
                NextTurnBanner(phase: .routing, guidance: nil, destinationName: museum, onOpen: {}, onClose: {})
                NextTurnBanner(phase: .rerouting, guidance: guidance, destinationName: museum, onOpen: {}, onClose: {})
                NextTurnBanner(phase: .arrived, guidance: nil, destinationName: museum, onOpen: {}, onClose: {})
                NextTurnBanner(phase: .failed("Apple Maps can't be reached. Check the internet connection."), guidance: nil, destinationName: museum, onOpen: {}, onClose: {})
            }
            .padding()
        }
        .background(DashBackground())
        .preferredColorScheme(.dark)
    }
}

#Preview("British") {
    BannerStates()
        .environment(\.dashLook, .british)
}

#Preview("German") {
    BannerStates()
        .environment(\.dashLook, .german)
}
#endif

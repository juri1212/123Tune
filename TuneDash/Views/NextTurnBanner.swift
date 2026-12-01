import SwiftUI

/// The next turn, above the rev counter: arrow, distance, instruction and ETA.
struct NextTurnBanner: View {
    let phase: NavigationModel.Phase
    let guidance: NavigationModel.Guidance?
    let destinationName: String?
    /// One line of instruction, for the landscape column.
    var compact = false
    var onClose: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            glyph
                .frame(width: compact ? 48 : 58, height: compact ? 48 : 58)
            VStack(alignment: .leading, spacing: 2) {
                headline
                Text(detail)
                    .font(compact ? .footnote : .subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(compact ? 1 : 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if closable {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 30, height: 30)
                        .background(Color.white.opacity(0.08), in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
        }
        .padding(compact ? 10 : 12)
        .background(Color.white.opacity(0.06), in: .rect(cornerRadius: 18))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var isGuiding: Bool {
        phase == .guiding && guidance != nil
    }

    private var closable: Bool {
        switch phase {
        case .arrived, .failed: true
        default: false
        }
    }

    @ViewBuilder
    private var glyph: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Group {
            switch phase {
            case .guiding:
                if let guidance {
                    ManeuverGlyph(maneuver: guidance.maneuver)
                        .padding(compact ? 5 : 6)
                } else {
                    ProgressView()
                }
            case .locating, .routing, .idle:
                ProgressView()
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
        .foregroundStyle(isGuiding || phase == .arrived ? Color.black : Color.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isGuiding || phase == .arrived ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.white.opacity(0.08)), in: shape)
    }

    @ViewBuilder
    private var headline: some View {
        if isGuiding, let guidance {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(RoadDistance.format(guidance.distance))
                    .font(.system(compact ? .title2 : .title, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Spacer(minLength: 4)
                Text("\(Date.now.addingTimeInterval(guidance.remainingTime), format: .dateTime.hour().minute()) · \(RoadDistance.format(guidance.remainingDistance))")
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
        } else {
            Text(title)
                .font((compact ? Font.headline : .title3).weight(.semibold))
                .lineLimit(1)
        }
    }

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
}

#if DEBUG
#Preview("States") {
    let guidance = NavigationModel.Guidance.sample
    ScrollView {
        VStack(spacing: 12) {
            NextTurnBanner(phase: .guiding, guidance: guidance, destinationName: "Mercedes-Benz Museum") {}
            NextTurnBanner(
                phase: .guiding,
                guidance: .init(maneuver: .roundabout(81), instructions: "At the roundabout, take the first exit onto Mercedes-Jellinek-Straße towards Daimler and Mercedes-Benz-Besucher Werk", distance: 1_440, remainingDistance: 9_320, remainingTime: 1_700),
                destinationName: "Mercedes-Benz Museum"
            ) {}
            NextTurnBanner(phase: .guiding, guidance: .init(maneuver: .arrive, instructions: "The destination is on your right", distance: 60, remainingDistance: 60, remainingTime: 10), destinationName: "Mercedes-Benz Museum") {}
            NextTurnBanner(phase: .guiding, guidance: guidance, destinationName: "Mercedes-Benz Museum", compact: true) {}
            NextTurnBanner(phase: .routing, guidance: nil, destinationName: "Mercedes-Benz Museum") {}
            NextTurnBanner(phase: .rerouting, guidance: guidance, destinationName: "Mercedes-Benz Museum") {}
            NextTurnBanner(phase: .arrived, guidance: nil, destinationName: "Mercedes-Benz Museum") {}
            NextTurnBanner(phase: .failed("Apple Maps can't be reached. Check the internet connection."), guidance: nil, destinationName: "Mercedes-Benz Museum") {}
        }
        .padding()
    }
    .background(.black)
    .preferredColorScheme(.dark)
    .tint(.orange)
}
#endif

import SwiftUI

struct StatusBadge: View {
    let status: LinkStatus
    let target: ConnectionTarget?
    let isStale: Bool
    /// Connected, the engine stands: battery and temperature only.
    let isEngineOff: Bool
    let updateRate: Int
    let firmware: String?

    var body: some View {
        HStack(spacing: 10) {
            Jewel(color: color, lit: lit)
                .frame(width: 16, height: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(Vintage.font(.subheadline, size: 15))
                    .foregroundStyle(Vintage.ivory)
                Text(subtitle)
                    .font(Vintage.font(.caption, size: 12))
                    .foregroundStyle(Vintage.ivory.opacity(0.55))
            }
            .lineLimit(1)
        }
        .padding(.vertical, 8)
        .padding(.leading, 10)
        .padding(.trailing, 16)
        .trimPlate(Capsule())
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        switch status {
        case .disconnected: Vintage.cream(0.4)
        case .connecting: Vintage.amber
        case .connected: isStale ? Vintage.amber : Vintage.lamp
        case .retrying: Vintage.ruby
        }
    }

    private var lit: Bool {
        status != .disconnected
    }

    private var title: String {
        switch status {
        case .disconnected: "Not connected"
        case .connecting: "Connecting…"
        case .connected: target?.title ?? "Connected"
        case .retrying: "\(target?.title ?? "Device") unavailable"
        }
    }

    private var subtitle: String {
        switch status {
        case .disconnected:
            return "Connect in Settings"
        case .connecting:
            return target?.detail ?? ""
        case .connected:
            guard !isStale else {
                guard isEngineOff else { return "Connected, waiting for data" }
                return firmware.map { "Engine not running · fw \($0)" } ?? "Engine not running"
            }
            var parts = [target?.detail ?? "", "\(updateRate) Hz"]
            if let firmware { parts.append("fw \(firmware)") }
            return parts.joined(separator: " · ")
        case .retrying(let reason):
            return reason
        }
    }
}

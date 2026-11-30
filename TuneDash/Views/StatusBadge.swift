import SwiftUI

struct StatusBadge: View {
    let status: LinkStatus
    let target: ConnectionTarget?
    let isStale: Bool
    let updateRate: Int
    let firmware: String?

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(color)
                .frame(width: 9, height: 9)
                .shadow(color: color, radius: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 14)
        .background(Color.white.opacity(0.06), in: .capsule)
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        switch status {
        case .disconnected: .gray
        case .connecting: .yellow
        case .connected: isStale ? .orange : .green
        case .retrying: .red
        }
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
            return "Tap the antenna to connect"
        case .connecting:
            return target?.detail ?? ""
        case .connected:
            guard !isStale else { return "Connected, waiting for data" }
            var parts = [target?.detail ?? "", "\(updateRate) Hz"]
            if let firmware { parts.append("fw \(firmware)") }
            return parts.joined(separator: " · ")
        case .retrying(let reason):
            return reason
        }
    }
}

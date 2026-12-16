import SwiftUI

/// The connection in plain words, for the status pill and the sheet it opens.
/// The pill gets a short title and one line of detail; the sheet a sentence
/// and the technical details.
struct ConnectionSummary {
    let status: LinkStatus
    let target: ConnectionTarget?
    let isStale: Bool
    /// Connected, the engine stands: battery and temperature only.
    let isEngineOff: Bool
    let updateRate: Int
    let firmware: String?
    /// The unit to reconnect to, such as the car the demo disconnected.
    let savedTarget: ConnectionTarget?

    var isDemo: Bool { target == .demo }

    /// The car (or tune-sim) the demo replaced, if one is saved.
    private var waitingCar: String? {
        guard isDemo, let savedTarget, savedTarget != .demo else { return nil }
        return savedTarget.title
    }

    var color: Color {
        if isDemo { return Vintage.demo }
        return switch status {
        case .disconnected: Vintage.cream(0.4)
        case .connecting: Vintage.amber
        case .connected: isStale && !isEngineOff ? Vintage.amber : Vintage.lamp
        // Usually just the car switched off: nothing alarming, it reconnects by itself.
        case .retrying: Vintage.amber
        }
    }

    var isLit: Bool { status != .disconnected }

    var title: String {
        if isDemo {
            return status == .connected ? "Demo, not your car" : "Starting the demo…"
        }
        return switch status {
        case .disconnected: "Not connected"
        case .connecting: "Connecting…"
        case .connected: target?.title ?? "Connected"
        case .retrying: "Car off or out of range"
        }
    }

    var subtitle: String {
        if isDemo {
            if let waitingCar { return "\(waitingCar) reconnects when the demo ends" }
            return "A simulated engine drives the gauges"
        }
        switch status {
        case .disconnected:
            return "Tap to connect"
        case .connecting:
            return target.map { "To \($0.title)" } ?? ""
        case .connected:
            if !isStale { return "Live data" }
            return isEngineOff ? "Engine off, battery and temperature only" : "Connected, waiting for data"
        case .retrying:
            return "Reconnects automatically"
        }
    }

    /// What's going on, in a sentence or two, for the top of the sheet.
    var explanation: String {
        if isDemo {
            let car = waitingCar.map {
                " \($0) is disconnected while the demo runs, and reconnects by itself when you end it."
            } ?? ""
            return "The gauges show a simulated engine, not your car. Record saves a sample drive, marked Demo in Recordings." + car
        }
        let name = target?.title ?? "your 123\\TUNE+"
        switch status {
        case .disconnected:
            return "TuneDash isn't connected to an ignition. Choose your 123\\TUNE+ in Settings, or try the demo."
        case .connecting:
            return "Looking for \(name). This takes a few seconds once the ignition is switched on."
        case .connected:
            if !isStale {
                return "Connected to \(name). The gauges show live data from the ignition, about \(updateRate) updates a second."
            }
            if isEngineOff {
                return "Connected to \(name). The engine isn't running, so the ignition only reports battery and temperature. The other gauges come alive when you start the engine."
            }
            return "Connected to \(name), waiting for its first readings."
        case .retrying:
            return "\(name) can't be reached. The ignition is probably switched off, or the car is out of Bluetooth range. TuneDash keeps trying every 2 seconds and reconnects by itself, nothing to do."
        }
    }

    /// How the app talks to the ignition.
    var connectionKind: String? {
        guard let target else { return nil }
        return switch target {
        #if TCP_LINK
        case .simulator(let host, let port): "tune-sim at \(host):\(port)"
        #endif
        case .bluetooth: "Bluetooth"
        case .demo: "Simulated in the app"
        }
    }

    /// `11 a second`, while live data arrives.
    var updates: String {
        guard status == .connected else { return "None" }
        if !isStale { return "\(updateRate) a second" }
        return isEngineOff ? "Battery and temperature every 2 s" : "None yet"
    }

    /// The reason the last attempt failed, while retrying.
    var lastError: String? {
        if case .retrying(let reason) = status { return reason }
        return nil
    }
}

/// The connection pill at the top of the dashboard. Tapping it shows
/// `ConnectionDetailsSheet`.
struct StatusBadge: View {
    let summary: ConnectionSummary

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if summary.isDemo {
                    // A different shape as well as colour, so it reads as "not the car" at a glance.
                    Image(systemName: "play.circle.fill")
                        .resizable()
                        .foregroundStyle(Vintage.ink, Vintage.demo)
                        .shadow(color: Vintage.demo.opacity(0.8), radius: 6)
                } else {
                    Jewel(color: summary.color, lit: summary.isLit)
                }
            }
            .frame(width: 16, height: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(summary.title)
                    .font(Vintage.font(.subheadline, size: 15))
                    .foregroundStyle(summary.isDemo ? Vintage.demo : Vintage.ivory)
                Text(summary.subtitle)
                    .font(Vintage.font(.caption, size: 12))
                    .foregroundStyle(Vintage.ivory.opacity(0.6))
            }
            // Wrap rather than cut off; two lines each are plenty.
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Vintage.ivory.opacity(0.35))
        }
        .padding(.vertical, 8)
        .padding(.leading, 10)
        .padding(.trailing, 12)
        .frame(minHeight: 44)
        .trimPlate(Capsule())
        .contentShape(Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Shows the connection details")
    }
}

/// What the pill says in full: the connection in plain words, then the
/// technical details. Changing the connection happens in Settings.
struct ConnectionDetailsSheet: View {
    @Environment(DashboardModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var onOpenSettings: () -> Void

    var body: some View {
        let summary = model.connectionSummary
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Circle()
                            .fill(summary.color.opacity(summary.isLit ? 1 : 0.5))
                            .frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(summary.title).font(.headline)
                            Text(summary.explanation)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    if summary.isDemo {
                        Button("End demo") {
                            model.endDemo()
                            dismiss()
                        }
                    }
                }

                Section("Details") {
                    if let target = model.target {
                        LabeledContent("Device", value: target.title)
                    }
                    if let kind = summary.connectionKind {
                        LabeledContent("Connection", value: kind)
                    }
                    LabeledContent("Updates", value: summary.updates)
                    if let firmware = model.firmware {
                        LabeledContent("Ignition firmware", value: firmware)
                    }
                    if summary.isDemo, let saved = model.savedTarget {
                        LabeledContent("Your car", value: "\(saved.title), disconnected")
                    }
                    if let error = summary.lastError {
                        LabeledContent("Last attempt", value: error)
                    }
                }

                Section {
                    Button {
                        onOpenSettings()
                    } label: {
                        Label("Connection settings", systemImage: "gearshape")
                    }
                } footer: {
                    Text("TuneDash only reads from the ignition. It never changes its settings or curves.")
                }
            }
            .navigationTitle("Connection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

extension DashboardModel {
    var connectionSummary: ConnectionSummary {
        ConnectionSummary(
            status: status, target: target, isStale: isStale, isEngineOff: isEngineOff,
            updateRate: updateRate, firmware: firmware, savedTarget: savedTarget
        )
    }
}

#Preview("Pills") {
    let car = ConnectionTarget.bluetooth(id: UUID(), name: "123\\TUNE+")
    VStack(alignment: .leading, spacing: 12) {
        StatusBadge(summary: .init(status: .connected, target: car, isStale: false, isEngineOff: false, updateRate: 11, firmware: "41-10-45", savedTarget: car))
        StatusBadge(summary: .init(status: .connected, target: car, isStale: true, isEngineOff: true, updateRate: 0, firmware: "41-10-45", savedTarget: car))
        StatusBadge(summary: .init(status: .retrying("The peripheral disconnected"), target: car, isStale: true, isEngineOff: false, updateRate: 0, firmware: nil, savedTarget: car))
        StatusBadge(summary: .init(status: .connected, target: .demo, isStale: false, isEngineOff: false, updateRate: 10, firmware: nil, savedTarget: car))
        StatusBadge(summary: .init(status: .disconnected, target: nil, isStale: true, isEngineOff: false, updateRate: 0, firmware: nil, savedTarget: nil))
    }
    .padding()
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(DashBackground())
}

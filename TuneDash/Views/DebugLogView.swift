import SwiftUI

/// Shows the latest debug-log lines and shares the whole log.
struct DebugLogView: View {
    @AppStorage(DebugLog.everyPacketKey) private var logEveryPacket = false
    @State private var markerCount = 0
    @State private var confirmingClear = false

    var body: some View {
        // The log isn't observable; redraw once a second instead of on every line.
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            List {
                Section {
                    ShareLink(item: DebugLogExport(), preview: SharePreview("TuneDash debug log")) {
                        Label("Share log", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        markerCount += 1
                        DebugLog.log(.app, "----- Marker \(markerCount) -----")
                    } label: {
                        Label("Add marker", systemImage: "flag")
                    }
                    Toggle("Log every packet", isOn: $logEveryPacket)
                        .onChange(of: logEveryPacket) {
                            DebugLog.log(.app, "Log every packet: \(logEveryPacket ? "on" : "off")")
                        }
                } footer: {
                    Text("Share sends the whole log as a text file, for example by AirDrop, Mail or Messages. Tap Add marker when something happens at the car, such as starting the engine, to find the moment later. Without Log every packet, the first 200 packets after each connect are logged and then a summary every 10 seconds.")
                }

                Section("Latest lines") {
                    ForEach(DebugLog.shared.recent.reversed()) { entry in
                        Text(verbatim: entry.text)
                            .font(.caption2.monospaced())
                            .textSelection(.enabled)
                    }
                }

                Section {
                    Button("Clear log", role: .destructive) {
                        confirmingClear = true
                    }
                }
            }
        }
        .navigationTitle("Debug log")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Clear the debug log?", isPresented: $confirmingClear, titleVisibility: .visible) {
            Button("Clear log", role: .destructive) {
                DebugLog.shared.clear()
            }
        }
    }
}

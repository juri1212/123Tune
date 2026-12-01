import SwiftUI

/// The recorded drives: share one as a GPX file, or swipe to delete it.
struct RecordingsView: View {
    @Environment(DashboardModel.self) private var model

    var body: some View {
        let recorder = model.recorder
        List {
            if recorder.recordings.isEmpty {
                ContentUnavailableView(
                    "No recordings",
                    systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                    description: Text("Tap Record on the dashboard to record a drive.")
                )
            } else {
                Section {
                    ForEach(recorder.recordings) { recording in
                        row(recording, isRecording: recording.url == recorder.session?.url)
                    }
                    .onDelete { offsets in
                        for recording in offsets.map({ recorder.recordings[$0] }) {
                            recorder.delete(recording)
                        }
                    }
                } footer: {
                    Text("Each recording is a GPX file with the track, the GPS speed and the ignition's readings, about once a second. Tap one to share it. The files are also in the Files app, under On My \(UIDevice.current.model) › TuneDash.")
                }
            }
        }
        .navigationTitle("Recordings")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { recorder.reload() }
    }

    @ViewBuilder
    private func row(_ recording: Recording, isRecording: Bool) -> some View {
        let title = recording.startedAt.formatted(date: .abbreviated, time: .shortened)
        if isRecording {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text("Recording…")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            .deleteDisabled(true)
        } else {
            ShareLink(item: recording.url, preview: SharePreview(recording.url.deletingPathExtension().lastPathComponent)) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        // Color.primary, not .primary: inside the link, .primary is the tint.
                        Text(title)
                            .foregroundStyle(Color.primary)
                        Text(details(recording))
                            .font(.caption)
                            .foregroundStyle(Color.secondary)
                    }
                    Spacer()
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
    }

    /// `12 min · 340 KB`
    private func details(_ recording: Recording) -> String {
        let length = Duration.seconds(recording.duration.rounded())
        let duration = recording.duration < 60
            ? length.formatted(.units(allowed: [.seconds], width: .abbreviated))
            : length.formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        return "\(duration) · \(recording.size.formatted(.byteCount(style: .file)))"
    }
}

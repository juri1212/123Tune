import SwiftUI

/// The recorded drives, with the town each started in and how far it went: tap one to
/// play it back on the map and the dashboard, share it as a GPX file, or swipe to delete it.
struct RecordingsView: View {
    @Environment(DashboardModel.self) private var model
    @AppStorage(SpeedUnit.storageKey) private var speedUnit = SpeedUnit.localDefault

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
                } footer: {
                    Text("Each recording is a GPX file with the track, the GPS speed and the ignition's readings, about once a second. The town where a drive started comes from Apple Maps. Tap one to replay it on the map, or swipe right to share it. Swipe left to delete one; that can't be undone. \(storageNote(usesICloud: recorder.usesICloud))")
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
        } else {
            let entry = model.recorder.details.entry(for: recording)
            NavigationLink {
                DriveViewer(recording: recording)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title)
                        if recording.isDemo { DemoTag() }
                    }
                    if let place = entry?.place, !place.isEmpty {
                        Text(place)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 4) {
                        if !recording.isDownloaded {
                            Image(systemName: "icloud.and.arrow.down")
                                .accessibilityLabel("In iCloud, not downloaded yet")
                        }
                        if !recording.hasTrack {
                            Text("\(Image(systemName: "location.slash")) No GPS")
                                .foregroundStyle(.orange)
                                .accessibilityLabel("No GPS track, ignition data only")
                            Text("·")
                        }
                        Text(details(recording, distance: entry?.distance))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .task(id: recording) { model.recorder.details.load(recording) }
            // A file still only in iCloud can't be shared until it's downloaded.
            .contextMenu {
                if recording.isDownloaded { shareLink(recording) }
            }
            .swipeActions(edge: .leading) {
                if recording.isDownloaded {
                    shareLink(recording)
                        .tint(.blue)
                }
            }
            // No full-swipe delete: swiping only reveals the button.
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button("Delete", systemImage: "trash", role: .destructive) {
                    model.recorder.delete(recording)
                }
                .tint(.red)
            }
        }
    }

    private func shareLink(_ recording: Recording) -> some View {
        ShareLink(item: recording.url, preview: SharePreview(recording.url.deletingPathExtension().lastPathComponent)) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
    }

    private func storageNote(usesICloud: Bool) -> String {
        if usesICloud {
            return "They're kept in iCloud Drive, so they show up on your other devices too, and in the Files app under iCloud Drive › TuneDash. Deleting one here deletes it everywhere."
        }
        return "The files are in the Files app, under On My \(UIDevice.current.model) › TuneDash. With iCloud Drive on for TuneDash, they also show up on your other devices."
    }

    /// `12 min · 24.3 km · 340 KB`, without the distance until the file has been read.
    private func details(_ recording: Recording, distance: Double?) -> String {
        let length = Duration.seconds(recording.duration.rounded())
        let duration = recording.duration < 60
            ? length.formatted(.units(allowed: [.seconds], width: .abbreviated))
            : length.formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        let parts = [duration, distance.map(speedUnit.distance(meters:)), recording.size.formatted(.byteCount(style: .file))]
        return parts.compactMap(\.self).joined(separator: " · ")
    }
}

/// Marks the sample drive a demo recording saved, so it isn't taken for one of
/// the car's.
struct DemoTag: View {
    var body: some View {
        Label("Demo", systemImage: "play.circle.fill")
            .labelStyle(.titleAndIcon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.purple)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(.purple.opacity(0.15), in: Capsule())
            .accessibilityLabel("Demo drive, not recorded from your car")
    }
}

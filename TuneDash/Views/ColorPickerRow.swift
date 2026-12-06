import SwiftUI
import UIKit

/// The settings row for the car's body colour. It opens a sheet with Cancel and Done, so
/// it's clear when a colour is kept: the system colour picker has only a close button,
/// which people read as cancel, although the picker applies every colour at once.
struct BodyColourRow: View {
    @AppStorage(BodyColour.storageKey) private var bodyColour = BodyColour.standard
    @State private var editing = false

    var body: some View {
        Button {
            editing = true
        } label: {
            // A plain Label, as in the other rows, so its icon lines up with theirs.
            LabeledContent {
                Circle()
                    .fill(bodyColour.color)
                    .frame(width: 26, height: 26)
                    .overlay(Circle().strokeBorder(.separator, lineWidth: 1))
            } label: {
                Label {
                    Text("Body colour").foregroundStyle(.primary)
                } icon: {
                    Image(systemName: "car.side")
                }
            }
        }
        .sheet(isPresented: $editing) {
            BodyColourSheet(saved: $bodyColour)
        }
    }
}

/// Picks the body colour from period paints or the system colour picker, on a draft that
/// only Done keeps. The cockpit at the top shows the draft as it changes.
private struct BodyColourSheet: View {
    @Binding var saved: BodyColour
    @State private var draft: BodyColour
    @State private var presenter = ColorPickerPresenter()
    @Environment(\.dismiss) private var dismiss
    @AppStorage("gauge.maxRPM") private var maxRPM = 8000.0
    @AppStorage("gauge.redline") private var redline = 5500.0
    @AppStorage("gauge.dialName") private var dialName = RevCounterGauge.defaultDialName
    @AppStorage(TemperatureUnit.storageKey) private var temperatureUnit = TemperatureUnit.localDefault
    @AppStorage(SpeedUnit.storageKey) private var speedUnit = SpeedUnit.localDefault

    init(saved: Binding<BodyColour>) {
        _saved = saved
        _draft = State(initialValue: saved.wrappedValue)
    }

    /// Colours of the period, by their everyday names.
    private static let paints: [(name: String, colour: BodyColour)] = [
        ("Signal red", .standard),
        ("Racing green", BodyColour(red: 0.05, green: 0.24, blue: 0.15)),
        ("Old English white", BodyColour(red: 0.91, green: 0.89, blue: 0.80)),
        ("Ice blue", BodyColour(red: 0.62, green: 0.76, blue: 0.84)),
        ("Primrose", BodyColour(red: 0.93, green: 0.84, blue: 0.45)),
        ("Deep blue", BodyColour(red: 0.10, green: 0.20, blue: 0.40)),
        ("Silver", BodyColour(red: 0.70, green: 0.71, blue: 0.72)),
        ("Black", BodyColour(red: 0.06, green: 0.06, blue: 0.07)),
    ]

    /// Compared as stored, `#RRGGBB`, so a paint read back from settings still matches.
    private func isDraft(_ colour: BodyColour) -> Bool { colour.rawValue == draft.rawValue }

    private var isCustom: Bool { !Self.paints.contains { isDraft($0.colour) } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    preview
                        .listRowInsets(EdgeInsets())
                }

                Section("Period colours") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 14) {
                        ForEach(Self.paints, id: \.name) { paint in
                            swatch(paint.name, paint.colour)
                        }
                    }
                    .padding(.vertical, 6)
                }

                Section {
                    Button {
                        presenter.present(
                            title: "Custom colour",
                            selection: Binding(get: { draft.color }, set: { draft = BodyColour($0) })
                        )
                    } label: {
                        LabeledContent {
                            if isCustom {
                                Image(systemName: "checkmark").foregroundStyle(.tint)
                            }
                        } label: {
                            Label {
                                Text("Custom colour…").foregroundStyle(.primary)
                            } icon: {
                                Image(systemName: "paintpalette")
                            }
                        }
                    }
                } footer: {
                    Text("Your car's paint shows beyond the windscreen when a drive plays back. Done keeps the colour; Cancel goes back to the one you had.")
                }
            }
            .navigationTitle("Body colour")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        saved = draft
                        dismiss()
                    }
                }
            }
            // A swipe down would drop the choice silently.
            .interactiveDismissDisabled(draft.rawValue != saved.rawValue)
            .background(PresentationAnchor(presenter: presenter))
        }
    }

    /// The replay's cockpit under a little sky, painted in the draft.
    private var preview: some View {
        GeometryReader { proxy in
            let size = CockpitDash.size(width: proxy.size.width, height: .infinity)
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [Color(red: 0.42, green: 0.62, blue: 0.85), Color(red: 0.78, green: 0.86, blue: 0.92)],
                    startPoint: .top, endPoint: .bottom
                )
                CockpitDash(
                    readings: DashReadings(rpm: 850, speed: 0, voltage: 13.9, temperature: 70, advance: 12),
                    maxRPM: maxRPM, redline: redline, dialName: dialName,
                    speedUnit: speedUnit, temperatureUnit: temperatureUnit, paint: draft,
                    steering: 0, plate: nil, size: size, footroom: 0
                )
            }
        }
        .frame(height: 200)
        .clipped()
        .animation(.easeInOut(duration: 0.25), value: draft.rawValue)
        .accessibilityHidden(true)
    }

    private func swatch(_ name: String, _ colour: BodyColour) -> some View {
        Button {
            draft = colour
        } label: {
            VStack(spacing: 6) {
                Circle()
                    .fill(colour.color)
                    .frame(width: 40, height: 40)
                    .overlay(Circle().strokeBorder(.separator, lineWidth: 1))
                    .padding(3)
                    .overlay {
                        if isDraft(colour) {
                            Circle().strokeBorder(.tint, lineWidth: 2.5)
                        }
                    }
                Text(name)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isDraft(colour) ? .isSelected : [])
    }
}

/// Presents a `UIColorPickerViewController` from the topmost view controller of the anchor's
/// window. It has to be presented modally itself, not embedded in a SwiftUI sheet: its
/// eyedropper dismisses the picker and then presents it again from the same presenter,
/// which raises an exception when the picker is a child of another view controller.
private final class ColorPickerPresenter: NSObject, UIColorPickerViewControllerDelegate {
    weak var anchor: UIView?
    private var selection: Binding<Color>?

    func present(title: String, selection: Binding<Color>) {
        var responder: UIResponder? = anchor
        while let next = responder, !(next is UIViewController) { responder = next.next }
        guard var top = responder as? UIViewController else { return }
        while let presented = top.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        guard !(top is UIColorPickerViewController) else { return }

        self.selection = selection
        let picker = UIColorPickerViewController()
        picker.title = title
        picker.supportsAlpha = false
        picker.selectedColor = UIColor(selection.wrappedValue)
        picker.delegate = self
        if let sheet = picker.sheetPresentationController {
            // Half height first, so the painted cockpit and Cancel and Done stay in sight.
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        top.present(picker, animated: true)
    }

    func colorPickerViewController(_ picker: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
        selection?.wrappedValue = Color(uiColor: color)
    }

    func colorPickerViewControllerDidFinish(_ picker: UIColorPickerViewController) {
        selection = nil
    }
}

/// An invisible view that gives the presenter access to the sheet's window.
private struct PresentationAnchor: UIViewRepresentable {
    let presenter: ColorPickerPresenter

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        presenter.anchor = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        presenter.anchor = view
    }
}

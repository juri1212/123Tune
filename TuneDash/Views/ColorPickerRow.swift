import SwiftUI
import UIKit

/// A form row that opens the system colour picker when tapped anywhere on it.
/// SwiftUI's `ColorPicker` only responds to taps on its swatch, unlike the other rows in a `Form`.
///
/// `UIColorPickerViewController` has to be presented modally itself, not embedded in a SwiftUI sheet:
/// its eyedropper dismisses the picker and then presents it again from the same presenter,
/// which raises an exception when the picker is a child of another view controller.
struct ColorPickerRow<Label: View>: View {
    let title: String
    @Binding var selection: Color
    @ViewBuilder var label: Label
    @State private var presenter = ColorPickerPresenter()

    var body: some View {
        Button {
            presenter.present(title: title, selection: $selection)
        } label: {
            HStack {
                label
                    .foregroundStyle(.primary)
                Spacer()
                Circle()
                    .fill(selection)
                    .frame(width: 26, height: 26)
                    .overlay(Circle().strokeBorder(.separator, lineWidth: 1))
            }
            .contentShape(Rectangle())
        }
        .background(PresentationAnchor(presenter: presenter))
    }
}

/// Presents a `UIColorPickerViewController` from the topmost view controller of the row's window.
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
            sheet.detents = [.medium(), .large()]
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

/// An invisible view that gives the presenter access to the row's window.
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

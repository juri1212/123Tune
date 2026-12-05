import SwiftUI
import UIKit

/// A form row that opens the system colour picker when tapped anywhere on it.
/// SwiftUI's `ColorPicker` only responds to taps on its swatch, unlike the other rows in a `Form`.
struct ColorPickerRow<Label: View>: View {
    let title: String
    @Binding var selection: Color
    @ViewBuilder var label: Label
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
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
        .sheet(isPresented: $isPresented) {
            SystemColorPicker(title: title, selection: $selection)
                .ignoresSafeArea()
                .presentationDetents([.medium, .large])
        }
    }
}

private struct SystemColorPicker: UIViewControllerRepresentable {
    let title: String
    @Binding var selection: Color
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIColorPickerViewController {
        let picker = UIColorPickerViewController()
        picker.title = title
        picker.supportsAlpha = false
        picker.selectedColor = UIColor(selection)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIColorPickerViewController, context: Context) {
        context.coordinator.parent = self
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UIColorPickerViewControllerDelegate {
        var parent: SystemColorPicker

        init(parent: SystemColorPicker) { self.parent = parent }

        func colorPickerViewController(_ picker: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
            parent.selection = Color(uiColor: color)
        }

        func colorPickerViewControllerDidFinish(_ picker: UIColorPickerViewController) {
            parent.dismiss()
        }
    }
}

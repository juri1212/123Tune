import SwiftUI
import TuneDashCore

extension DashElement {
    /// Its name in menus and for VoiceOver.
    var title: String {
        switch self {
        case .revCounter: "Rev counter"
        case .rpmReadout: "Rpm in figures"
        case .speedometer: "Speedometer"
        case .gForce: "G-force"
        case .temperature: "Temperature"
        case .battery: "Battery"
        case .advance: "Advance"
        case .driveTile: "Speed and Record"
        }
    }

    var symbol: String {
        switch self {
        case .revCounter: "gauge.with.needle"
        case .rpmReadout: "textformat.123"
        case .speedometer: "speedometer"
        case .gForce: "scope"
        case .temperature: "thermometer.medium"
        case .battery: "minus.plus.batteryblock"
        case .advance: "timer"
        case .driveTile: "record.circle"
        }
    }
}

extension DashSize {
    var letter: String {
        switch self {
        case .small: "S"
        case .medium: "M"
        case .large: "L"
        }
    }

    var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        }
    }
}

/// An element's handles while the dashboard is being arranged: a dashed outline to drag
/// it by, a minus to take it away and, on gauges, a size button that steps through small,
/// medium and large. The element itself stops taking taps meanwhile. On a round gauge the
/// buttons sit on its rim, top left and bottom right.
struct ArrangeHandles: ViewModifier {
    let item: DashItem
    let isArranging: Bool
    /// True while it's dragged: then it shows only as a faint ghost where it will land.
    let isLifted: Bool
    /// Varies the jiggle, so the elements don't all tilt in step.
    let seed: Int
    let space: NamedCoordinateSpace
    var onDrag: (DragGesture.Value) -> Void
    var onDrop: () -> Void
    var onRemove: () -> Void
    var onResize: (DashSize) -> Void
    var onMove: (Int) -> Void

    private var shape: AnyShape {
        item.element.isGauge ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    func body(content: Content) -> some View {
        content
            .allowsHitTesting(!isArranging)
            .accessibilityHidden(isArranging)
            .opacity(isLifted ? 0.18 : 1)
            .overlay {
                if isArranging {
                    shape
                        .stroke(Vintage.ivory.opacity(isLifted ? 0.6 : 0.35), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                        .padding(item.element.isGauge ? -3 : -5)
                        .allowsHitTesting(false)
                    catcher
                }
            }
            .overlay {
                if isArranging && !isLifted {
                    GeometryReader { proxy in
                        // On the rim of a round gauge, 45° up the left and down the right.
                        let inset = item.element.isGauge ? min(proxy.size.width, proxy.size.height) * 0.146 : 0
                        if item.element.isRemovable {
                            removeButton.position(x: inset, y: inset)
                        }
                        if item.element.isGauge {
                            sizeButton.position(x: proxy.size.width - inset, y: proxy.size.height - inset)
                        }
                    }
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .modifier(Jiggle(isOn: isArranging && !isLifted, seed: seed))
    }

    /// Takes the drag anywhere on the element, and stands in for it with VoiceOver.
    private var catcher: some View {
        shape
            .fill(Color.clear)
            .contentShape(shape)
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: space)
                    .onChanged(onDrag)
                    .onEnded { _ in onDrop() }
            )
            .accessibilityElement()
            .accessibilityLabel(item.element.title)
            .accessibilityValue(item.element.isGauge ? item.size.title : "")
            .accessibilityHint("Swipe up or down to move it or change its size")
            .accessibilityActions {
                Button("Move earlier") { onMove(-1) }
                Button("Move later") { onMove(1) }
                if item.element.isGauge {
                    if let larger = item.size.larger { Button("Larger") { onResize(larger) } }
                    if let smaller = item.size.smaller { Button("Smaller") { onResize(smaller) } }
                }
                if item.element.isRemovable { Button("Remove") { onRemove() } }
            }
    }

    private var removeButton: some View {
        Button(action: onRemove) {
            Image(systemName: "minus")
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(Color.black)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Vintage.ivory))
                .overlay(Circle().stroke(Color.black.opacity(0.5), lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(item.element.title)")
    }

    private var sizeButton: some View {
        let next = item.size.next
        return Button {
            onResize(next)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: next > item.size ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left")
                    .font(.system(size: 10, weight: .heavy))
                Text(item.size.letter)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
            }
            .foregroundStyle(Color.black)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(Capsule().fill(Vintage.ivory))
            .overlay(Capsule().stroke(Color.black.opacity(0.5), lineWidth: 1))
            .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Size, \(item.size.title)")
        .accessibilityHint("Makes it \(next.title.lowercased())")
    }
}

/// The Home Screen's sign that things can be moved: a slight, steady rocking.
private struct Jiggle: ViewModifier {
    var isOn: Bool
    var seed: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tilted = false

    private var active: Bool { isOn && !reduceMotion }

    func body(content: Content) -> some View {
        let degrees = active ? (tilted ? 0.8 : -0.8) : 0
        content
            .rotationEffect(.degrees(degrees))
            .animation(
                active ? .easeInOut(duration: 0.13 + 0.015 * Double(seed % 4)).repeatForever(autoreverses: true) : .snappy(duration: 0.2),
                value: tilted
            )
            .task(id: active) {
                tilted = false
                guard active else { return }
                // Start from one side, so it rocks evenly about upright.
                try? await Task.sleep(for: .milliseconds(20 + 25 * (seed % 3)))
                tilted = true
            }
    }
}

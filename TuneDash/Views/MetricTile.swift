import SwiftUI

/// A small auxiliary instrument: black plate, chrome edge, cream lettering.
struct MetricTile: View {
    let title: String
    let value: String
    let unit: String
    var tint: Color = Vintage.ivory
    var dimmed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(Vintage.font(.caption2, size: 11))
                .tracking(1.5)
                .foregroundStyle(Vintage.ivory.opacity(0.55))
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(Vintage.font(.title2, size: 24))
                    .foregroundStyle(tint)
                Text(unit)
                    .font(Vintage.font(.footnote, size: 13))
                    .foregroundStyle(Vintage.ivory.opacity(0.55))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
        .chromePlate(RoundedRectangle(cornerRadius: 12))
        .opacity(dimmed ? 0.45 : 1)
        .accessibilityElement(children: .combine)
    }
}

import SwiftUI

/// Monochrome black-and-white design system.
/// Pure black surfaces, white hairline borders, white type and accents.
/// Colour lives only in the pet artwork itself.
enum TewTheme {
    static let backgroundDeep = Color(red: 0.02, green: 0.02, blue: 0.02)
    static let backgroundRaised = Color(red: 0.05, green: 0.05, blue: 0.05)

    static let cardFill = Color.white.opacity(0.06)
    static let cardFillStrong = Color.white.opacity(0.11)
    static let cardStroke = Color.white.opacity(0.12)
    static let cardStrokeBright = Color.white

    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.55)
    static let textTertiary = Color.white.opacity(0.32)

    /// The single UI accent: white.
    static let accent = Color.white
    static let accentDim = Color.white.opacity(0.60)

    static let tileRadius: CGFloat = 18
    static let heroRadius: CGFloat = 22
    static let chipRadius: CGFloat = 12
}

/// Flat black backdrop. No gradients.
struct TewBackground: View {
    var body: some View {
        Color(red: 0.02, green: 0.02, blue: 0.02)
            .ignoresSafeArea()
    }
}

/// Squircle glass tile seen in macOS Control Center (monochrome).
struct TewTile<Content: View>: View {
    var radius: CGFloat = TewTheme.tileRadius
    var fill: Color = TewTheme.cardFill
    var stroke: Color = TewTheme.cardStroke
    var strokeWidth: CGFloat = 1
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(stroke, lineWidth: strokeWidth)
            )
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// Circular icon chip in monochrome white.
struct TewIconChip: View {
    let systemImage: String
    var isActive: Bool = true
    var size: CGFloat = 34

    private var tint: Color { isActive ? Color.white : TewTheme.textTertiary }

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(isActive ? 0.10 : 0.04))
                .overlay(Circle().strokeBorder(Color.white.opacity(isActive ? 0.22 : 0.10), lineWidth: 1))
            Image(systemName: systemImage)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
    }
}

/// Labelled tile used for the metric / window grids (Image 1 style).
struct TewGridTile<Content: View>: View {
    var isSelected: Bool = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack(alignment: .topTrailing) {
            content()
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .background(Circle().fill(Color.black.opacity(0.45)))
                    .padding(5)
            }
        }
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: TewTheme.tileRadius, style: .continuous)
                .fill(isSelected ? TewTheme.cardFillStrong : TewTheme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: TewTheme.tileRadius, style: .continuous)
                .strokeBorder(isSelected ? TewTheme.cardStrokeBright : TewTheme.cardStroke,
                              lineWidth: isSelected ? 1.5 : 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: TewTheme.tileRadius, style: .continuous))
    }
}

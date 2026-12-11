import SwiftUI

/// Black-and-crème design system.
/// Pure black surfaces, warm crème hairlines/type/accents (yellow-leaning).
enum TewTheme {
    static let backgroundDeep = Color(red: 0.02, green: 0.02, blue: 0.02)
    static let backgroundRaised = Color(red: 0.05, green: 0.05, blue: 0.05)

    /// Warm crème (yellowish) — the UI accent replacing white.
    static let creme = Color(red: 1.00, green: 0.93, blue: 0.80)
    /// Slightly deeper golden crème for selected/active accents.
    static let accent = Color(red: 1.00, green: 0.89, blue: 0.64)
    static let accentDim = creme.opacity(0.60)

    static let cardFill = creme.opacity(0.06)
    static let cardFillStrong = creme.opacity(0.12)
    static let cardStroke = creme.opacity(0.14)
    static let cardStrokeBright = accent

    static let textPrimary = Color(red: 1.00, green: 0.96, blue: 0.87)
    static let textSecondary = creme.opacity(0.55)
    static let textTertiary = creme.opacity(0.32)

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

    private var tint: Color { isActive ? TewTheme.textPrimary : TewTheme.textTertiary }

    var body: some View {
        ZStack {
            Circle()
                .fill(TewTheme.creme.opacity(isActive ? 0.10 : 0.04))
                .overlay(Circle().strokeBorder(TewTheme.creme.opacity(isActive ? 0.24 : 0.10), lineWidth: 1))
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
                    .foregroundStyle(TewTheme.accent)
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

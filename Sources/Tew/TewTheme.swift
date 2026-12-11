import AppKit
import SwiftUI

/// Black-and-crème design system.
/// Pure black surfaces, warm crème hairlines/type/accents (yellow-leaning).
///
/// The accent is user-customisable (Settings → Accent). Layering rule:
/// **surfaces never follow the accent** — backgrounds stay pure black and
/// card fills/strokes/hairlines use the fixed neutral `creme` below. The
/// accent drives only accent elements (switches, selected strokes, links,
/// tints) and the text tints derived from it (`textPrimary/Secondary/
/// Tertiary`). Every view reading `TewTheme.*` picks up a new accent on its
/// next render (views observe the coordinator, which publishes accent
/// changes). The pet artwork in `PetLayerRenderer` deliberately does not
/// follow the UI accent either.
enum TewTheme {
    static let backgroundDeep = Color(red: 0.02, green: 0.02, blue: 0.02)
    static let backgroundRaised = Color(red: 0.05, green: 0.05, blue: 0.05)

    static let tileRadius: CGFloat = 18
    static let heroRadius: CGFloat = 22
    static let chipRadius: CGFloat = 12

    // MARK: - Live palette

    /// The original golden-crème accent, used when no custom accent is set.
    static let defaultAccentHex = "#FFE3A3"
    private static let defaultAccent = NSColor(srgbRed: 1.00, green: 0.89, blue: 0.64, alpha: 1)
    // Main-actor UI state in practice (written only via the coordinator).
    nonisolated(unsafe) private static var currentAccent = defaultAccent

    /// Fixed neutral crème for surfaces/hairlines — deliberately NOT derived
    /// from the accent, so card backgrounds never change colour.
    static let creme = Color(red: 1.00, green: 0.93, blue: 0.80)
    /// The live accent (custom colour, or the default golden crème).
    static var accent: Color { Color(nsColor: currentAccent) }
    static var accentDim: Color { accent.opacity(0.60) }

    // Surfaces: fixed neutrals, independent of the accent.
    static var cardFill: Color { creme.opacity(0.06) }
    static var cardFillStrong: Color { creme.opacity(0.12) }
    static var cardStroke: Color { creme.opacity(0.14) }
    static var cardStrokeBright: Color { accent }

    // Text: tinted by the accent (blended toward white so it stays legible
    // on black). With the default accent these reproduce the original
    // warm-white text colours.
    static var textPrimary: Color { Color(nsColor: blend(currentAccent, with: .white, amount: 0.65)) }
    static var textSecondary: Color { Color(nsColor: blend(currentAccent, with: .white, amount: 0.35)).opacity(0.55) }
    static var textTertiary: Color { Color(nsColor: blend(currentAccent, with: .white, amount: 0.35)).opacity(0.32) }

    // MARK: - Accent application

    /// Current accent as an AppKit colour (for non-SwiftUI UI, e.g. the
    /// menu-bar keystroke count text layer).
    static var accentNSColor: NSColor { currentAccent }

    static var isUsingDefaultAccent: Bool {
        hexString(fromNS: currentAccent) == defaultAccentHex
    }

    /// Applies a custom accent hex (`#RRGGBB`); nil/invalid restores the
    /// default golden-crème accent. Only the accent (and the text tints
    /// derived from it) change — surfaces stay fixed neutral/black.
    static func applyAccentHex(_ hex: String?) {
        guard let hex, let color = nsColor(fromHex: hex) else {
            currentAccent = defaultAccent
            return
        }
        currentAccent = color
    }

    static func applyAccent(_ color: Color) {
        applyAccentHex(hexString(from: color))
    }

    // MARK: - Hex helpers

    /// `"#RRGGBB"` uppercase, accepting input with or without `#`.
    static func normalizedHex(_ input: String) -> String? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, text.allSatisfy({ $0.isHexDigit }) else { return nil }
        return "#" + text.uppercased()
    }

    static func hexString(from color: Color) -> String {
        hexString(fromNS: NSColor(color))
    }

    static func hexString(fromNS color: NSColor) -> String {
        let c = srgb(color)
        func byte(_ v: CGFloat) -> Int { max(0, min(255, Int(round(v * 255)))) }
        return String(format: "#%02X%02X%02X", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
    }

    static func nsColor(fromHex hex: String) -> NSColor? {
        guard let normalized = normalizedHex(hex),
              let value = UInt32(normalized.dropFirst(), radix: 16) else { return nil }
        return NSColor(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255.0,
            green: CGFloat((value >> 8) & 0xFF) / 255.0,
            blue: CGFloat(value & 0xFF) / 255.0,
            alpha: 1
        )
    }

    private static func srgb(_ color: NSColor) -> NSColor {
        color.usingColorSpace(.sRGB) ?? color
    }

    private static func blend(_ color: NSColor, with other: NSColor, amount: CGFloat) -> NSColor {
        let a = srgb(color)
        let b = srgb(other)
        let t = max(0, min(1, amount))
        func mix(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
        return NSColor(
            srgbRed: mix(a.redComponent, b.redComponent),
            green: mix(a.greenComponent, b.greenComponent),
            blue: mix(a.blueComponent, b.blueComponent),
            alpha: 1
        )
    }
}

/// Small-caps section header used across the island and Settings windows.
struct TewSectionLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(TewTheme.textTertiary)
    }
}

/// Primary pill button (accent fill, black text) — mirrors the island's
/// Share button. Use instead of system `.borderedProminent`.
struct TewPrimaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.black.opacity(configuration.isPressed ? 0.7 : 1))
            .padding(.horizontal, compact ? 10 : 14)
            .padding(.vertical, compact ? 5 : 8)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(TewTheme.accent.opacity(configuration.isPressed ? 0.8 : 1))
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(isEnabled ? 1 : 0.5)
    }
}

/// Secondary pill button (raised tile fill, primary text) — mirrors the
/// island's Settings… button. Use instead of system bordered buttons.
struct TewSecondaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .semibold, design: .rounded))
            .foregroundStyle(TewTheme.textPrimary.opacity(configuration.isPressed ? 0.7 : 1))
            .padding(.horizontal, compact ? 10 : 14)
            .padding(.vertical, compact ? 5 : 8)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(TewTheme.cardFillStrong)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(TewTheme.cardStroke, lineWidth: 1)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(isEnabled ? 1 : 0.5)
    }
}

/// Text field matching the island name field (plain, tile fill + hairline).
struct TewTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .font(.system(size: 13, design: .rounded))
            .foregroundStyle(TewTheme.textPrimary)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(TewTheme.creme.opacity(0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(TewTheme.creme.opacity(0.14), lineWidth: 1)
            )
    }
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

/// Accent switch used for every boolean preference in Tew.
/// Drawn manually because the system switch's tint is not reliably honoured
/// in Tew's popover window (ON tracks rendered grey and tinted links rendered
/// system blue). This component always paints the accent track when on.
struct TewSwitch: View {
    @Binding var isOn: Bool
    var accessibilityLabelText: String = ""

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                isOn.toggle()
            }
        } label: {
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(isOn ? TewTheme.accent : TewTheme.creme.opacity(0.20))
                Circle()
                    .fill(Color.white)
                    .frame(width: 16, height: 16)
                    .shadow(color: Color.black.opacity(0.25), radius: 1.5, y: 1)
                    .offset(x: isOn ? 18 : 2)
            }
            .frame(width: 36, height: 20)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabelText)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .help(accessibilityLabelText)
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

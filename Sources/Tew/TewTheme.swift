import AppKit
import SwiftUI
import TewCore

/// Obsidian-and-crème design system with curated designer presets.
/// Surfaces stay pure obsidian black and body text stays crisp neutral off-white
/// so readability is never compromised; presets tint only focal accents
/// (switches, primary buttons, live rhythm bars, selected strokes, and menu bar counts).
enum TewTheme {
    static let backgroundDeep = Color(red: 0.025, green: 0.025, blue: 0.028)
    static let backgroundRaised = Color(red: 0.055, green: 0.055, blue: 0.060)

    static let tileRadius: CGFloat = 16
    static let heroRadius: CGFloat = 20
    static let chipRadius: CGFloat = 12

    // MARK: - Curated theme presets

    nonisolated(unsafe) private static var currentPreset: TewThemePreset = .obsidianCreme

    static var activePreset: TewThemePreset { currentPreset }

    static func applyPreset(_ preset: TewThemePreset) {
        currentPreset = preset
    }

    static func nsColor(for preset: TewThemePreset) -> NSColor {
        switch preset {
        case .obsidianCreme:
            return NSColor(srgbRed: 1.00, green: 0.89, blue: 0.64, alpha: 1) // #FFE3A3
        case .pureMono:
            return NSColor(srgbRed: 0.95, green: 0.95, blue: 0.96, alpha: 1) // #F2F2F5
        case .matcha:
            return NSColor(srgbRed: 0.53, green: 0.88, blue: 0.71, alpha: 1) // #87E0B5
        case .amber:
            return NSColor(srgbRed: 1.00, green: 0.71, blue: 0.28, alpha: 1) // #FFB547
        }
    }

    static func swatchColor(for preset: TewThemePreset) -> Color {
        Color(nsColor: nsColor(for: preset))
    }

    /// Fixed warm neutral crème for subtle surfaces & hairlines.
    static let creme = Color(red: 1.00, green: 0.95, blue: 0.86)

    /// Live preset accent (focal controls, live equalizer, switches, primary CTA).
    static var accentNSColor: NSColor { nsColor(for: currentPreset) }
    static var accent: Color { Color(nsColor: accentNSColor) }
    static var accentDim: Color { accent.opacity(0.55) }

    // Semantic agent status accents (kept consistent across presets)
    static let amberAlert = Color(red: 0.99, green: 0.66, blue: 0.14)
    static let mintLive = Color(red: 0.38, green: 0.88, blue: 0.66)

    static func providerNSColor(for provider: AgentProvider) -> NSColor {
        switch provider {
        case .claudeCode: NSColor(srgbRed: 0.85, green: 0.47, blue: 0.34, alpha: 1)  // Anthropic Terracotta #D97757
        case .codex: NSColor(srgbRed: 0.06, green: 0.64, blue: 0.50, alpha: 1)       // OpenAI Emerald #10A37F
        case .cursor: NSColor(srgbRed: 0.34, green: 0.78, blue: 0.98, alpha: 1)      // Cursor Ice Cyan #57C7FA
        case .antigravity: NSColor(srgbRed: 0.35, green: 0.56, blue: 0.98, alpha: 1) // Google Antigravity Blue #598FFA
        case .opencode: NSColor(srgbRed: 0.96, green: 0.66, blue: 0.20, alpha: 1)    // OpenCode Terminal Amber #F5A833
        }
    }

    static func providerColor(for provider: AgentProvider) -> Color {
        Color(nsColor: providerNSColor(for: provider))
    }

    static func providerGradient(for provider: AgentProvider) -> LinearGradient {
        switch provider {
        case .claudeCode:
            return LinearGradient(
                colors: [Color(red: 0.92, green: 0.54, blue: 0.38), Color(red: 0.80, green: 0.40, blue: 0.28)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        case .codex:
            return LinearGradient(
                colors: [Color(red: 0.12, green: 0.78, blue: 0.60), Color(red: 0.05, green: 0.56, blue: 0.45)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        case .cursor:
            return LinearGradient(
                colors: [Color(red: 0.88, green: 0.95, blue: 1.00), Color(red: 0.30, green: 0.74, blue: 0.98)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        case .antigravity:
            return LinearGradient(
                colors: [
                    Color(red: 0.26, green: 0.52, blue: 0.96), // Google Blue
                    Color(red: 0.28, green: 0.74, blue: 0.44), // Google Green
                    Color(red: 0.96, green: 0.73, blue: 0.22), // Google Yellow
                    Color(red: 0.92, green: 0.34, blue: 0.30), // Google Red
                ],
                startPoint: .bottomLeading, endPoint: .topTrailing
            )
        case .opencode:
            return LinearGradient(
                colors: [Color(red: 0.98, green: 0.76, blue: 0.34), Color(red: 0.92, green: 0.54, blue: 0.16)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        }
    }

    // Surfaces: fixed neutrals independent of preset
    static var cardFill: Color { Color.white.opacity(0.055) }
    static var cardFillStrong: Color { Color.white.opacity(0.105) }
    static var cardStroke: Color { Color.white.opacity(0.11) }
    static var cardStrokeBright: Color { accent }

    // Crisp, high-contrast neutral typography on obsidian
    static let textPrimary = Color(red: 0.98, green: 0.97, blue: 0.95)
    static let textSecondary = Color.white.opacity(0.58)
    static let textTertiary = Color.white.opacity(0.34)
}

/// Small-caps section header used across the island and Settings windows.
struct TewSectionLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9.5, weight: .bold))
            .tracking(0.85)
            .foregroundStyle(TewTheme.textTertiary)
    }
}

/// Primary pill button (accent fill, black text).
struct TewPrimaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.black.opacity(configuration.isPressed ? 0.7 : 1))
            .padding(.horizontal, compact ? 11 : 15)
            .padding(.vertical, compact ? 6 : 8)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(TewTheme.accent.opacity(configuration.isPressed ? 0.82 : 1))
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .opacity(isEnabled ? 1 : 0.45)
    }
}

/// Secondary pill button (raised tile fill, crisp primary text).
struct TewSecondaryButtonStyle: ButtonStyle {
    var compact: Bool = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .semibold, design: .rounded))
            .foregroundStyle(TewTheme.textPrimary.opacity(configuration.isPressed ? 0.7 : 1))
            .padding(.horizontal, compact ? 11 : 14)
            .padding(.vertical, compact ? 6 : 8)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(TewTheme.cardFillStrong)
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(TewTheme.cardStroke, lineWidth: 1)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .opacity(isEnabled ? 1 : 0.45)
    }
}

/// Text field matching the obsidian tile aesthetic.
struct TewTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .font(.system(size: 13, design: .rounded))
            .foregroundStyle(TewTheme.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.white.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.13), lineWidth: 1)
            )
    }
}

/// Flat obsidian backdrop.
struct TewBackground: View {
    var body: some View {
        TewTheme.backgroundDeep
            .ignoresSafeArea()
    }
}

/// Squircle glass tile.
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

/// Circular icon chip.
struct TewIconChip: View {
    let systemImage: String
    var isActive: Bool = true
    var activeColor: Color? = nil
    var size: CGFloat = 32

    private var tint: Color {
        isActive ? (activeColor ?? TewTheme.textPrimary) : TewTheme.textTertiary
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(isActive ? 0.09 : 0.035))
                .overlay(Circle().strokeBorder(Color.white.opacity(isActive ? 0.18 : 0.08), lineWidth: 1))
            Image(systemName: systemImage)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
    }
}

/// Accent switch used for every boolean preference in Tew.
/// Drawn manually so popovers and borderless windows always render the crisp accent track.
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
                    .fill(isOn ? TewTheme.accent : Color.white.opacity(0.16))
                Circle()
                    .fill(isOn ? Color.black.opacity(0.85) : Color.white)
                    .frame(width: 15, height: 15)
                    .shadow(color: Color.black.opacity(0.25), radius: 1.5, y: 1)
                    .offset(x: isOn ? 18.5 : 2.5)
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

/// Selectable tile for sprites and theme cards.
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
                    .background(Circle().fill(Color.black.opacity(0.55)))
                    .padding(6)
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

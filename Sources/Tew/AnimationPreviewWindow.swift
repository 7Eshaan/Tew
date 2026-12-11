import AppKit
import SwiftUI
import TewCore

/// Pure Core Animation NSView host for displaying `PetLayerRenderer` inside SwiftUI without continuous SwiftUI redraws.
struct PetLayerCanvasView: NSViewRepresentable {
    let coordinator: PetCoordinator
    let style: PetRenderStyle
    let forcedDarkAppearance: Bool?
    var forcedSelection: SpriteSelection? = nil
    var onTap: (() -> Void)?

    func makeNSView(context: Context) -> PetHostNSView {
        let view = PetHostNSView(coordinator: coordinator, style: style, forcedDarkAppearance: forcedDarkAppearance, forcedSelection: forcedSelection)
        view.onTap = onTap
        return view
    }

    func updateNSView(_ nsView: PetHostNSView, context: Context) {
        nsView.onTap = onTap
        nsView.updateAppearance(forcedDarkAppearance: forcedDarkAppearance)
    }

    final class PetHostNSView: NSView {
        private let coordinator: PetCoordinator
        private let renderer: PetLayerRenderer
        private var forcedDark: Bool?
        var onTap: (() -> Void)?

        init(coordinator: PetCoordinator, style: PetRenderStyle, forcedDarkAppearance: Bool?, forcedSelection: SpriteSelection? = nil) {
            self.coordinator = coordinator
            self.forcedDark = forcedDarkAppearance
            let scale = NSScreen.main?.backingScaleFactor ?? 2.0
            self.renderer = PetLayerRenderer(size: CGSize(width: 120, height: 90), scale: scale, style: style)
            super.init(frame: NSRect(x: 0, y: 0, width: 120, height: 90))
            wantsLayer = true
            layer?.addSublayer(renderer.rootLayer)
            updateAppearance(forcedDarkAppearance: forcedDarkAppearance)
            coordinator.registerPreviewRenderer(renderer, forcedSelection: forcedSelection)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        deinit {
            let r = renderer
            let c = coordinator
            Task { @MainActor in
                c.unregisterPreviewRenderer(r)
            }
        }

        override func layout() {
            super.layout()
            let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
            renderer.updateLayout(size: bounds.size, scale: scale)
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            updateAppearance(forcedDarkAppearance: forcedDark)
        }

        override func mouseDown(with event: NSEvent) {
            onTap?()
        }

        func updateAppearance(forcedDarkAppearance: Bool?) {
            forcedDark = forcedDarkAppearance
            if let dark = forcedDarkAppearance {
                renderer.applyAppearance(NSAppearance(named: dark ? .darkAqua : .aqua) ?? effectiveAppearance)
            } else {
                renderer.applyAppearance(effectiveAppearance)
            }
        }
    }
}

struct AnimationPreviewWindowView: View {
    @ObservedObject var coordinator: PetCoordinator
    @ObservedObject var inputMonitor: InputMonitorService

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Top stage: Large full-color preview + 1:1 Menu Bar light/dark previews
            HStack(spacing: 14) {
                VStack(spacing: 6) {
                    ZStack(alignment: .bottomTrailing) {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(TewTheme.creme.opacity(0.05))
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(TewTheme.creme.opacity(0.12), lineWidth: 1)
                            )

                        PetLayerCanvasView(
                            coordinator: coordinator,
                            style: .fullColor,
                            forcedDarkAppearance: true,
                            onTap: { coordinator.triggerPetted() }
                        )
                        .padding(8)

                        Text("Click Tew to pet")
                            .font(.system(size: 10.5))
                            .foregroundStyle(TewTheme.textTertiary)
                            .padding(8)
                    }
                    .frame(width: 220, height: 150)

                    HStack(spacing: 8) {
                        StatePill(state: coordinator.uiPetState)
                        Text("\(coordinator.uiLiveKPM) KPM")
                            .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(TewTheme.textSecondary)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    TewSectionLabel("Menu Bar Readability — 1:1")

                    MenuBarSwatch(title: "Light Menu Bar", background: Color(white: 0.94), darkAppearance: false, coordinator: coordinator)
                    MenuBarSwatch(title: "Dark Menu Bar", background: Color(white: 0.14), darkAppearance: true, coordinator: coordinator)
                    MenuBarSwatch(
                        title: "Vibrant Wallpaper",
                        background: LinearGradient(colors: [.indigo, .pink], startPoint: .leading, endPoint: .trailing),
                        darkAppearance: true,
                        coordinator: coordinator
                    )

                    HStack(spacing: 12) {
                        Label(String(format: "%.2f%% CPU", coordinator.liveCPUPercent), systemImage: "cpu")
                        Label(String(format: "%.1f MB", coordinator.liveMemoryMB), systemImage: "memorychip")
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(TewTheme.textTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Typing Speed Slider & Live Mode
            TewSectionLabel("Typing Speed & State Feel")

            TewTile {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        TewSwitch(isOn: $coordinator.useManualSlider, accessibilityLabelText: "Drive with Slider")
                        Text("Drive with Slider")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(TewTheme.textPrimary)

                        Spacer()

                        Text(coordinator.useManualSlider
                             ? String(format: "%.0f KPM (%.1f keys/s)", coordinator.manualKPM, coordinator.manualKPM / 60.0)
                             : "Live Keyboard (\(inputMonitor.mode.rawValue))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(TewTheme.textTertiary)
                            .lineLimit(1)
                    }

                    HStack {
                        Text("0")
                            .font(.system(size: 10.5))
                            .foregroundStyle(TewTheme.textTertiary)
                        Slider(value: $coordinator.manualKPM, in: 0...800) {
                            Text("Typing Speed")
                        }
                        .onChange(of: coordinator.manualKPM) { _, _ in
                            if !coordinator.useManualSlider {
                                coordinator.useManualSlider = true
                            }
                        }
                        Text("800 KPM")
                            .font(.system(size: 10.5))
                            .foregroundStyle(TewTheme.textTertiary)
                    }

                    HStack(spacing: 8) {
                        Button("Left Paw") { coordinator.triggerTap(isLeft: true) }
                        Button("Right Paw") { coordinator.triggerTap(isLeft: false) }
                        Button("Pet Tew") { coordinator.triggerPetted() }
                        Button("Personal Best") { coordinator.triggerPersonalBest() }
                        Spacer()
                        Button("Wake") { coordinator.wakeUp() }
                        Button("Sleep Now") { coordinator.sleepNow() }
                    }
                    .buttonStyle(TewSecondaryButtonStyle(compact: true))
                }
                .padding(12)
            }

            // Secondary Motion Tuning & Sleep Timeout
            TewSectionLabel("Sleep & Secondary Motion")

            TewTile {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Text("Idle Sleep Timeout")
                            .font(.system(size: 12, design: .rounded))
                            .foregroundStyle(TewTheme.textSecondary)

                        HStack(spacing: 4) {
                            ForEach([(5.0, "5 sec (Test)"), (30.0, "30 sec"), (120.0, "2 min (Default)"), (300.0, "5 min")], id: \.0) { seconds, label in
                                let isSelected = coordinator.sleepTimeoutSeconds == seconds
                                Button {
                                    coordinator.sleepTimeoutSeconds = seconds
                                } label: {
                                    Text(label)
                                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium, design: .rounded))
                                        .foregroundStyle(isSelected ? TewTheme.textPrimary : TewTheme.textSecondary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(
                                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                .fill(isSelected ? TewTheme.cardFillStrong : Color.clear)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                        .strokeBorder(isSelected ? TewTheme.accent.opacity(0.55) : Color.clear, lineWidth: 1)
                                                )
                                        )
                                        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    HStack(spacing: 16) {
                        TuningSlider(label: "Squash", value: $coordinator.tuning.squashStrength, range: 0.3...1.8)
                        TuningSlider(label: "Tuft Stiff", value: $coordinator.tuning.tuftStiffness, range: 60...260)
                        TuningSlider(label: "Tuft Damp", value: $coordinator.tuning.tuftDamping, range: 4...24)
                        Button("Reset") {
                            coordinator.tuning = .default
                        }
                        .buttonStyle(TewSecondaryButtonStyle(compact: true))
                    }
                }
                .padding(12)
            }

            // Accessibility, Power & Input Permission
            HStack(spacing: 12) {
                TewTile {
                    VStack(alignment: .leading, spacing: 8) {
                        TewSectionLabel("Motion & Power")

                        HStack(spacing: 14) {
                            HStack(spacing: 6) {
                                TewSwitch(isOn: Binding(
                                    get: { coordinator.effectiveReduceMotion },
                                    set: { coordinator.overrideReduceMotion = $0 }
                                ), accessibilityLabelText: "Reduce Motion")
                                Text("Reduce Motion")
                                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(TewTheme.textPrimary)
                                    .lineLimit(1)
                            }
                            HStack(spacing: 6) {
                                TewSwitch(isOn: Binding(
                                    get: { coordinator.effectiveLowPowerMode },
                                    set: { coordinator.overrideLowPowerMode = $0 }
                                ), accessibilityLabelText: "Low Power")
                                Text("Low Power")
                                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(TewTheme.textPrimary)
                                    .lineLimit(1)
                            }
                            Button("Auto") {
                                coordinator.overrideReduceMotion = nil
                                coordinator.overrideLowPowerMode = nil
                            }
                            .buttonStyle(TewSecondaryButtonStyle(compact: true))
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                TewTile {
                    VStack(alignment: .leading, spacing: 8) {
                        TewSectionLabel("Input Monitoring")

                        HStack(spacing: 8) {
                            Circle()
                                .fill(inputMonitor.hasPermission ? TewTheme.accent : TewTheme.creme.opacity(0.35))
                                .frame(width: 8, height: 8)
                            Text(inputMonitor.hasPermission ? "Granted" : "Counter Mode")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(TewTheme.textPrimary)
                            if !inputMonitor.hasPermission {
                                Button("Grant") { inputMonitor.requestInputMonitoring() }
                                    .buttonStyle(TewPrimaryButtonStyle(compact: true))
                                Button("Settings") { inputMonitor.openInputMonitoringSettings() }
                                    .buttonStyle(TewSecondaryButtonStyle(compact: true))
                                if inputMonitor.mode == .needsRelaunch {
                                    Button("Relaunch") { inputMonitor.relaunchApp() }
                                        .buttonStyle(TewSecondaryButtonStyle(compact: true))
                                }
                            }
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(16)
        .frame(width: 660)
        .preferredColorScheme(.dark)
    }
}

private struct StatePill: View {
    let state: PetState

    private var isResting: Bool {
        state == .sleeping || state == .idle
    }

    var body: some View {
        Text(state.displayName)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(isResting ? TewTheme.creme.opacity(0.08) : TewTheme.accent.opacity(0.16)))
            .foregroundStyle(isResting ? TewTheme.textTertiary : TewTheme.accent)
    }
}

private struct MenuBarSwatch<S: ShapeStyle>: View {
    let title: String
    let background: S
    let darkAppearance: Bool
    let coordinator: PetCoordinator

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(background)
                    .frame(width: 60, height: 24)
                PetLayerCanvasView(
                    coordinator: coordinator,
                    style: .menuBarAdaptive,
                    forcedDarkAppearance: darkAppearance
                )
                .frame(width: 36, height: 22)
            }
            Text(title)
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(TewTheme.textSecondary)
            Spacer()
        }
    }
}

private struct TuningSlider: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(label): \(String(format: "%.1f", value))")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(TewTheme.textTertiary)
            Slider(value: $value, in: range)
                .controlSize(.small)
        }
    }
}

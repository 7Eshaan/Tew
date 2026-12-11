import AppKit
import SwiftUI
import TewCore

struct OnboardingWindowView: View {
    @ObservedObject var coordinator: PetCoordinator
    @ObservedObject var inputMonitor: InputMonitorService
    @ObservedObject var loginService: LaunchAtLoginService
    var onFinish: () -> Void

    @State private var step: Int = 0
    @State private var practiceText: String = ""

    var body: some View {
        ZStack {
            TewBackground()
            VStack(spacing: 16) {
                if step == 0 {
                    meetPetStep
                } else {
                    permissionStep
                }
            }
            .padding(22)
        }
        .frame(width: 440)
        .preferredColorScheme(.dark)
        .tint(TewTheme.accent)
    }

    private var meetPetStep: some View {
        VStack(spacing: 14) {
            TewTile(radius: 22, fill: TewTheme.creme.opacity(0.06), stroke: TewTheme.creme.opacity(0.14)) {
                PetLayerCanvasView(
                    coordinator: coordinator,
                    style: .fullColor,
                    forcedDarkAppearance: true,
                    onTap: { coordinator.triggerPetted() }
                )
                .padding(10)
            }
            .frame(width: 200, height: 132)

            VStack(spacing: 4) {
                Text("Meet your new coding buddy")
                    .font(.title3.bold())
                Text("Pick a look, give it a name, and type a few keys.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Picker("Sprite", selection: Binding(
                get: { coordinator.preferences.selectedBuiltInSprite },
                set: {
                    coordinator.preferences.selectedCustomSpriteID = nil
                    coordinator.preferences.selectedBuiltInSprite = $0
                }
            )) {
                ForEach(BuiltInSpriteID.allCases) { sprite in
                    Text(sprite.displayName).tag(sprite)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            HStack(spacing: 10) {
                Text("Name")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                TextField("Tew", text: $coordinator.preferences.petName)
                    .textFieldStyle(.roundedBorder)
            }

            TextField("Type here to see \(coordinator.preferences.petName) react…", text: $practiceText)
                .textFieldStyle(.roundedBorder)
                .onChange(of: practiceText) { oldVal, newVal in
                    let now = ProcessInfo.processInfo.systemUptime
                    let isDel = newVal.count < oldVal.count
                    let cat: KeyCategory = isDel ? .delete : (newVal.count.isMultiple(of: 2) ? .leftHand : .rightHand)
                    coordinator.stateMachine.recordKeyEvent(ReducedKeyEvent(timestamp: now, category: cat))
                    coordinator.wakeUp()
                }

            HStack {
                Spacer()
                Button("Continue →") {
                    practiceText = "" // discard immediately
                    withAnimation(.easeInOut(duration: 0.2)) {
                        step = 1
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var permissionStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(TewTheme.textPrimary)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Tew counts keys, it never reads them.")
                        .font(.headline)
                    Text("Zero accounts, zero analytics. Everything stays on your Mac.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                PermissionTierRow(
                    icon: "checkmark.circle.fill",
                    color: TewTheme.textPrimary,
                    title: "Works out of the box (no permission)",
                    detail: "Reacts to your typing speed and sleeps when you step away."
                )
                PermissionTierRow(
                    icon: "sparkles",
                    color: TewTheme.accent,
                    title: "Optional: Input Monitoring",
                    detail: "Unlocks left/right paw animation and precise keystroke counting (all-time total, live KPM, best burst & streaks). Tew reduces each key to a timestamp + hand side, then discards it — only aggregate counts are ever stored."
                )
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(TewTheme.creme.opacity(0.07))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(TewTheme.creme.opacity(0.10), lineWidth: 1)
                    )
            )

            HStack(spacing: 8) {
                TewSwitch(isOn: Binding(
                    get: { loginService.isEnabled },
                    set: { loginService.setEnabled($0) }
                ), accessibilityLabelText: "Launch Tew automatically at login")
                Text("Launch Tew automatically at login")
                    .font(.callout)
            }

            if inputMonitor.hasPermission {
                Label("Input Monitoring is enabled!", systemImage: "checkmark.circle.fill")
                    .font(.caption.bold())
                    .foregroundStyle(TewTheme.textPrimary)
            } else if inputMonitor.mode == .promptSuppressedFallback || inputMonitor.mode == .deniedFallback {
                HStack {
                    Text("If no prompt appeared, enable Tew in System Settings → Privacy & Security → Input Monitoring.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Button("Open Settings") {
                        inputMonitor.openInputMonitoringSettings()
                    }
                    .controlSize(.small)
                }
            } else if inputMonitor.mode == .needsRelaunch {
                HStack {
                    Text("Permission updated — relaunch Tew to start counting keystrokes.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Button("Relaunch") {
                        coordinator.preferences.hasCompletedOnboarding = true
                        inputMonitor.relaunchApp()
                    }
                    .controlSize(.small)
                }
            }

            HStack {
                Button("← Back") {
                    withAnimation(.easeInOut(duration: 0.2)) { step = 0 }
                }
                Spacer()
                if !inputMonitor.hasPermission {
                    Button("Skip for Now") {
                        coordinator.preferences.hasCompletedOnboarding = true
                        onFinish()
                    }
                    Button("Enable Input Monitoring") {
                        inputMonitor.requestInputMonitoring()
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button("Done") {
                        coordinator.preferences.hasCompletedOnboarding = true
                        onFinish()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
    }
}

private struct PermissionTierRow: View {
    let icon: String
    let color: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .font(.callout)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption.bold())
                Text(detail).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

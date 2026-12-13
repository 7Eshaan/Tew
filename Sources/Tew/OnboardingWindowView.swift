import AppKit
import SwiftUI
import TewCore

/// Frictionless 1-screen onboarding: pick a companion, press any key to see it
/// hammer the desk live, optionally enable Input Monitoring & Launch at Login, and go.
struct OnboardingWindowView: View {
    @ObservedObject var coordinator: PetCoordinator
    @ObservedObject var inputMonitor: InputMonitorService
    @ObservedObject var loginService: LaunchAtLoginService
    var onFinish: () -> Void

    @FocusState private var nameFocused: Bool
    @State private var keyMonitor: Any?
    @State private var tappedDemoCount: Int = 0

    var body: some View {
        ZStack {
            TewBackground()
            VStack(spacing: 16) {
                // Hero live pet preview
                VStack(spacing: 10) {
                    TewTile(
                        radius: 22,
                        fill: Color.white.opacity(0.055),
                        stroke: tappedDemoCount > 0 ? TewTheme.accent.opacity(0.55) : Color.white.opacity(0.12),
                        strokeWidth: tappedDemoCount > 0 ? 1.5 : 1
                    ) {
                        PetLayerCanvasView(
                            coordinator: coordinator,
                            style: .fullColor,
                            forcedDarkAppearance: true,
                            onTap: { coordinator.triggerPetted() }
                        )
                        .padding(10)
                    }
                    .frame(width: 210, height: 126)

                    VStack(spacing: 3) {
                        Text("Meet your new coding buddy")
                            .font(.system(size: 19, weight: .bold, design: .rounded))
                            .foregroundStyle(TewTheme.textPrimary)
                        Text(tappedDemoCount > 0
                             ? "Nice! Click \(coordinator.preferences.petName) to pet it too."
                             : "Press any key on your keyboard to watch it react.")
                            .font(.system(size: 12))
                            .foregroundStyle(tappedDemoCount > 0 ? TewTheme.accent : TewTheme.textSecondary)
                    }
                }
                .padding(.top, 16)

                // Companion picker + Name
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        ForEach(BuiltInSpriteID.allCases) { sprite in
                            let isSelected = coordinator.preferences.selectedCustomSpriteID == nil
                                && coordinator.preferences.selectedBuiltInSprite == sprite
                            Button {
                                coordinator.preferences.selectedCustomSpriteID = nil
                                coordinator.preferences.selectedBuiltInSprite = sprite
                                coordinator.triggerTap(isLeft: true)
                            } label: {
                                TewGridTile(isSelected: isSelected) {
                                    VStack(spacing: 3) {
                                        PetLayerCanvasView(
                                            coordinator: coordinator,
                                            style: .fullColor,
                                            forcedDarkAppearance: true,
                                            forcedSelection: .builtIn(sprite)
                                        )
                                        .frame(height: 44)
                                        Text(sprite.displayName)
                                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                                            .foregroundStyle(TewTheme.textPrimary)
                                            .lineLimit(1)
                                    }
                                    .padding(7)
                                    .frame(maxWidth: .infinity)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 10) {
                        TewSectionLabel("Name")
                        TextField("Tew", text: $coordinator.preferences.petName)
                            .textFieldStyle(TewTextFieldStyle())
                            .focused($nameFocused)
                    }
                }

                // Quick setup tile
                TewTile {
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            TewIconChip(
                                systemImage: inputMonitor.isCountingActive ? "checkmark.shield.fill" : "keyboard",
                                isActive: inputMonitor.isCountingActive,
                                activeColor: TewTheme.mintLive,
                                size: 30
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                Text(inputMonitor.isCountingActive ? "Keystroke Counter Active" : "Precise keystroke counter & left/right paws")
                                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(TewTheme.textPrimary)
                                Text(inputMonitor.isCountingActive
                                     ? "Counts key-downs only — never reads what you type."
                                     : "Optional permission · never inspects or stores typed text.")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(TewTheme.textSecondary)
                            }
                            Spacer()
                            if inputMonitor.isCountingActive {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(TewTheme.mintLive)
                            } else if inputMonitor.mode == .needsRelaunch || inputMonitor.mode == .promptSuppressedFallback {
                                HStack(spacing: 6) {
                                    Button("Settings") {
                                        inputMonitor.openInputMonitoringSettings()
                                    }
                                    .buttonStyle(TewSecondaryButtonStyle(compact: true))
                                    Button("Relaunch") {
                                        coordinator.preferences.hasCompletedOnboarding = true
                                        inputMonitor.relaunchApp()
                                    }
                                    .buttonStyle(TewPrimaryButtonStyle(compact: true))
                                }
                            } else if inputMonitor.mode == .deniedFallback {
                                Button("Open Settings") {
                                    inputMonitor.openInputMonitoringSettings()
                                }
                                .buttonStyle(TewSecondaryButtonStyle(compact: true))
                            } else {
                                Button("Enable") {
                                    inputMonitor.requestInputMonitoring()
                                }
                                .buttonStyle(TewSecondaryButtonStyle(compact: true))
                            }
                        }

                        Divider().overlay(Color.white.opacity(0.06))

                        HStack(spacing: 10) {
                            TewIconChip(systemImage: "power", isActive: loginService.isEnabled, size: 30)
                            Text("Launch automatically at login")
                                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                .foregroundStyle(TewTheme.textPrimary)
                            Spacer()
                            TewSwitch(isOn: Binding(
                                get: { loginService.isEnabled },
                                set: { loginService.setEnabled($0) }
                            ), accessibilityLabelText: "Launch automatically at login")
                        }
                    }
                    .padding(12)
                }

                // Footer
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Zero accounts · stays 100% on your Mac")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(TewTheme.textTertiary)
                        if !coordinator.detectedAgentProviders.isEmpty {
                            let names = coordinator.detectedAgentProviders.prefix(2).map(\.displayName).joined(separator: " & ")
                            Text("Detected \(names) — connect in Settings → AI Agents")
                                .font(.system(size: 10.5))
                                .foregroundStyle(TewTheme.textSecondary)
                        }
                    }
                    Spacer()
                    Button("Start →") {
                        let trimmed = coordinator.preferences.petName.trimmingCharacters(in: .whitespacesAndNewlines)
                        coordinator.preferences.petName = trimmed.isEmpty ? "Tew" : String(trimmed.prefix(24))
                        coordinator.preferences.hasCompletedOnboarding = true
                        onFinish()
                    }
                    .buttonStyle(TewPrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 20)
            .padding(.top, 12)
        }
        .frame(width: 468)
        .preferredColorScheme(.dark)
        .tint(TewTheme.accent)
        .onAppear {
            coordinator.refreshInstalledAgentHooks()
            installDemoKeyMonitor()
        }
        .onDisappear {
            removeDemoKeyMonitor()
        }
    }

    private func installDemoKeyMonitor() {
        removeDemoKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Only animate demo keypresses when not actively editing the name field
            if !nameFocused {
                let keyCode = Int64(event.keyCode)
                let hasShortcut = event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control)
                let category = KeyCategory.classify(keyCode: keyCode, hasCommandOrControl: hasShortcut)
                let now = ProcessInfo.processInfo.systemUptime
                coordinator.stateMachine.recordKeyEvent(ReducedKeyEvent(timestamp: now, category: category))
                coordinator.wakeUp()
                tappedDemoCount += 1
            }
            return event
        }
    }

    private func removeDemoKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }
}

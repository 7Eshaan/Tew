import AppKit
import SwiftUI

struct HiddenMenuBarWindowView: View {
    @ObservedObject var coordinator: PetCoordinator
    let reason: String
    var onOpenSettings: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        ZStack {
            TewBackground()
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    TewIconChip(systemImage: "menubar.arrow.up.rectangle", isActive: true, activeColor: TewTheme.amberAlert, size: 38)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your menu bar pet may be hidden")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(TewTheme.textPrimary)
                        Text(reason)
                            .font(.system(size: 12))
                            .foregroundStyle(TewTheme.textSecondary)
                    }
                }

                TewTile {
                    VStack(alignment: .leading, spacing: 10) {
                        FixRow(
                            number: "1",
                            title: "MacBook Notch or Crowded Menu Bar",
                            detail: "Hold ⌘ (Command) and drag other menu bar icons left/right, or quit unused menu bar apps to make room."
                        )
                        Divider().overlay(Color.white.opacity(0.06))
                        FixRow(
                            number: "2",
                            title: "Turned Off in System Settings",
                            detail: "Open System Settings → Control Center (or Menu Bar) and make sure Tew is enabled."
                        )
                        Divider().overlay(Color.white.opacity(0.06))
                        FixRow(
                            number: "3",
                            title: "Quick Shortcut Anytime",
                            detail: "Press ⌃⌥T anytime to open Tew's settings window even if the menu bar icon is crowded out."
                        )
                    }
                    .padding(12)
                }

                HStack(spacing: 8) {
                    Button("System Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(TewSecondaryButtonStyle(compact: true))

                    Button("Tew Settings", action: onOpenSettings)
                        .buttonStyle(TewSecondaryButtonStyle(compact: true))

                    Spacer()

                    Button("Got It", action: onDismiss)
                        .buttonStyle(TewPrimaryButtonStyle(compact: true))
                }
            }
            .padding(18)
        }
        .frame(width: 440)
        .preferredColorScheme(.dark)
        .tint(TewTheme.accent)
    }
}

private struct FixRow: View {
    let number: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .frame(width: 20, height: 20)
                .background(Circle().fill(TewTheme.accent.opacity(0.16)))
                .foregroundStyle(TewTheme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(TewTheme.textPrimary)
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(TewTheme.textSecondary)
            }
        }
    }
}

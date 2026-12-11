import AppKit
import SwiftUI

struct HiddenMenuBarWindowView: View {
    // Observed so theme (accent) changes re-render this window too.
    @ObservedObject var coordinator: PetCoordinator
    let reason: String
    var onOpenSettings: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        ZStack {
        TewBackground()
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "menubar.arrow.up.rectangle")
                    .font(.system(size: 30))
                    .foregroundStyle(.orange)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Your menu bar pet may be hidden")
                        .font(.headline)
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                FixRow(
                    number: "1",
                    title: "MacBook Notch or Crowded Menu Bar",
                    detail: "Hold ⌘ (Command) and drag other menu bar icons left/right, or quit unused menu bar apps to make room."
                )
                FixRow(
                    number: "2",
                    title: "Turned Off in System Settings",
                    detail: "Open System Settings → Control Center (or Menu Bar) and make sure Tew is enabled."
                )
                FixRow(
                    number: "3",
                    title: "Quick Shortcut Anytime",
                    detail: "Press ⌃⌥T anytime to open Tew's settings window even if the menu bar icon is crowded out."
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

            HStack {
                Button("Open System Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
                Button("Open Tew Settings") {
                    onOpenSettings()
                }
                Spacer()
                Button("Got It", action: onDismiss)
                    .buttonStyle(.borderedProminent)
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
                .font(.caption.bold())
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.accentColor.opacity(0.16)))
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption.bold())
                Text(detail).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

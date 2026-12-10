import Foundation
import ServiceManagement

@MainActor
final class LaunchAtLoginService: ObservableObject {
    @Published private(set) var isEnabled: Bool = false
    @Published private(set) var requiresApproval: Bool = false
    @Published private(set) var lastError: String?

    private static let launchAgentLabel = "com.tew.app"

    private var launchAgentPlistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(Self.launchAgentLabel).plist")
    }

    init() {
        refresh()
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        let plistExists = FileManager.default.fileExists(atPath: launchAgentPlistURL.path)
        isEnabled = (status == .enabled) || plistExists
        requiresApproval = (status == .requiresApproval) && !plistExists
    }

    func setEnabled(_ enable: Bool) {
        lastError = nil
        if enable {
            do {
                try SMAppService.mainApp.register()
                try? FileManager.default.removeItem(at: launchAgentPlistURL)
            } catch {
                // Ad-hoc signed builds (free distribution without Apple Developer ID)
                // trigger kSMErrorInvalidSignature on SMAppService; fall back to LaunchAgent plist.
                do {
                    try installLaunchAgentPlist()
                } catch let plistError {
                    lastError = plistError.localizedDescription
                }
            }
        } else {
            try? SMAppService.mainApp.unregister()
            try? FileManager.default.removeItem(at: launchAgentPlistURL)
        }
        refresh()
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private func installLaunchAgentPlist() throws {
        let dir = launchAgentPlistURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let executablePath = Bundle.main.executablePath
            ?? Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/Tew").path

        let plist: [String: Any] = [
            "Label": Self.launchAgentLabel,
            "ProgramArguments": [executablePath],
            "RunAtLoad": true,
            "ProcessType": "Interactive"
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: launchAgentPlistURL, options: .atomic)
    }
}

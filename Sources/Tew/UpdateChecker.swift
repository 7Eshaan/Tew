import AppKit
import Foundation
#if canImport(Sparkle)
import Sparkle
#endif

/// Handles Sparkle 2 updates when linked, or lightweight Appcast XML update checks
/// (`SUFeedURL` in Info.plist) as Tew's sole optional network interaction.
@MainActor
final class UpdateChecker: NSObject, ObservableObject {
    @Published private(set) var statusMessage: String = "Up to date"
    @Published private(set) var isChecking: Bool = false
    @Published private(set) var availableDownloadURL: URL?

    #if canImport(Sparkle)
    private var sparkleController: SPUStandardUpdaterController?
    #endif

    override init() {
        super.init()
        #if canImport(Sparkle)
        sparkleController = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
        #endif
    }

    func checkForUpdates() {
        #if canImport(Sparkle)
        sparkleController?.checkForUpdates(nil)
        return
        #else
        guard !isChecking else { return }
        guard let feedString = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
              let feedURL = URL(string: feedString) else {
            statusMessage = "Update feed URL not configured."
            return
        }

        isChecking = true
        availableDownloadURL = nil
        statusMessage = "Checking for updates…"

        Task {
            defer { isChecking = false }
            do {
                var req = URLRequest(url: feedURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
                req.setValue("Tew/\(currentMarketingVersion())", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: req)
                if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
                    statusMessage = "No published updates yet (HTTP \(http.statusCode))."
                    return
                }
                let parser = AppcastXMLParser()
                if let latest = parser.parseLatest(from: data) {
                    let currentBuild = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0
                    if latest.buildVersion > currentBuild {
                        availableDownloadURL = latest.enclosureURL
                        statusMessage = "Update available: v\(latest.shortVersion) (build \(latest.buildVersion))."
                    } else {
                        statusMessage = "You're on the latest version (v\(currentMarketingVersion()))."
                    }
                } else {
                    statusMessage = "You're on the latest version (v\(currentMarketingVersion()))."
                }
            } catch {
                statusMessage = "Update check failed: \(error.localizedDescription)"
            }
        }
        #endif
    }

    func openDownloadPage() {
        let url = availableDownloadURL ?? URL(string: "https://github.com/7Eshaan/Tew/releases")!
        NSWorkspace.shared.open(url)
    }

    private func currentMarketingVersion() -> String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    }
}

private struct AppcastEntry {
    let shortVersion: String
    let buildVersion: Int
    let enclosureURL: URL?
}

private final class AppcastXMLParser: NSObject, XMLParserDelegate {
    private var entries: [AppcastEntry] = []
    private var currentElement = ""
    private var currentShortVersion = ""
    private var currentBuild = 0
    private var currentEnclosure: URL?
    private var insideItem = false

    func parseLatest(from data: Data) -> AppcastEntry? {
        let xml = XMLParser(data: data)
        xml.delegate = self
        guard xml.parse() else { return nil }
        return entries.max(by: { $0.buildVersion < $1.buildVersion })
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        currentElement = elementName
        if elementName == "item" {
            insideItem = true
            currentShortVersion = ""
            currentBuild = 0
            currentEnclosure = nil
        } else if insideItem && elementName == "enclosure" {
            if let urlStr = attributeDict["url"] {
                currentEnclosure = URL(string: urlStr)
            }
            if let ver = attributeDict["sparkle:version"], let b = Int(ver) {
                currentBuild = b
            }
            if let sv = attributeDict["sparkle:shortVersionString"] {
                currentShortVersion = sv
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard insideItem else { return }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if currentElement == "sparkle:version", let b = Int(trimmed) {
            currentBuild = b
        } else if currentElement == "sparkle:shortVersionString" {
            currentShortVersion += trimmed
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "item" && insideItem {
            entries.append(AppcastEntry(shortVersion: currentShortVersion, buildVersion: currentBuild, enclosureURL: currentEnclosure))
            insideItem = false
        }
    }
}

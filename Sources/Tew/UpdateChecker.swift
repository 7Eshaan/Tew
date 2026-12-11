import AppKit
import Foundation

/// Checks the Sparkle-format appcast (`SUFeedURL` in Info.plist) for a newer
/// build and offers its enclosure URL for download. This manual check is
/// Tew's sole network interaction. (There is deliberately no Sparkle
/// dependency: the free distribution ships ad-hoc signed, so the maintainer
/// would first need to generate an EdDSA keypair and sign each release
/// before a real Sparkle updater — with a non-placeholder `SUPublicEDKey`
/// and a signed `appcast.xml` — could be linked in.)
@MainActor
final class UpdateChecker: NSObject, ObservableObject {
    @Published private(set) var statusMessage: String = "Up to date"
    @Published private(set) var isChecking: Bool = false
    @Published private(set) var availableDownloadURL: URL?

    func checkForUpdates() {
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

    /// "sparkle:version" -> "version" (element/attribute names may arrive
    /// with or without their namespace prefix depending on parser settings).
    private func localName(_ name: String) -> String {
        name.split(separator: ":").last.map(String.init) ?? name
    }

    private func attribute(_ name: String, in dict: [String: String]) -> String? {
        dict[name] ?? dict.first { key, _ in localName(key) == name }?.value
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let local = localName(elementName)
        currentElement = local
        if local == "item" {
            insideItem = true
            currentShortVersion = ""
            currentBuild = 0
            currentEnclosure = nil
        } else if insideItem && local == "enclosure" {
            if let urlStr = attribute("url", in: attributeDict) {
                currentEnclosure = URL(string: urlStr)
            }
            if let ver = attribute("version", in: attributeDict), let b = Int(ver) {
                currentBuild = b
            }
            if let sv = attribute("shortVersionString", in: attributeDict) {
                currentShortVersion = sv
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard insideItem else { return }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if currentElement == "version", let b = Int(trimmed) {
            currentBuild = b
        } else if currentElement == "shortVersionString" {
            currentShortVersion += trimmed
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if localName(elementName) == "item" && insideItem {
            entries.append(AppcastEntry(shortVersion: currentShortVersion, buildVersion: currentBuild, enclosureURL: currentEnclosure))
            insideItem = false
        }
    }
}

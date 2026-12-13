import AppKit
import SwiftUI
import TewCore

/// Official provider brand logos bundled as retina 128×128 transparent PNGs.
/// Uses safe optional bundle resolution only — NEVER calls SwiftPM's `Bundle.module`
/// accessor (which calls `fatalError` inside standalone `.app` bundles).
@MainActor
enum ProviderLogoStore {
    private static var cache: [AgentProvider: NSImage] = [:]
    private static var cgCache: [AgentProvider: CGImage] = [:]
    private static var monochromeCache: [String: CGImage] = [:]

    static func image(for provider: AgentProvider) -> NSImage? {
        if let cached = cache[provider] {
            return cached
        }
        let name = provider.rawValue // claude, codex, cursor, antigravity, opencode

        if let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "ProviderLogos")
            ?? Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Resources/ProviderLogos"),
           let img = NSImage(contentsOf: url) {
            cache[provider] = img
            return img
        }

        // Safe non-fatal fallback for `swift run` (looks up SwiftPM resource bundle via optional `Bundle(url:)`)
        let spmBundleURLs: [URL?] = [
            Bundle.main.resourceURL?.appendingPathComponent("Tew_Tew.bundle"),
            Bundle.main.bundleURL.appendingPathComponent("Tew_Tew.bundle"),
            Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("Tew_Tew.bundle"),
        ]
        for case let bundleURL? in spmBundleURLs {
            if let bundle = Bundle(url: bundleURL),
               let url = bundle.url(forResource: name, withExtension: "png", subdirectory: "Resources/ProviderLogos")
                ?? bundle.url(forResource: name, withExtension: "png", subdirectory: "ProviderLogos"),
               let img = NSImage(contentsOf: url) {
                cache[provider] = img
                return img
            }
        }

        return nil
    }

    static func cgImage(for provider: AgentProvider, monochromeTint: NSColor? = nil) -> CGImage? {
        if let tint = monochromeTint {
            let key = "\(provider.rawValue)-\(tint.description)"
            if let cached = monochromeCache[key] {
                return cached
            }
            guard let base = cgImage(for: provider, monochromeTint: nil) else { return nil }
            let w = base.width
            let h = base.height
            guard let ctx = CGContext(
                data: nil,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return base }
            let rect = CGRect(x: 0, y: 0, width: w, height: h)
            ctx.draw(base, in: rect)
            ctx.setBlendMode(.sourceIn)
            ctx.setFillColor(tint.cgColor)
            ctx.fill(rect)
            if let tinted = ctx.makeImage() {
                monochromeCache[key] = tinted
                return tinted
            }
            return base
        }

        if let cached = cgCache[provider] {
            return cached
        }
        guard let img = image(for: provider) else { return nil }
        var rect = CGRect(origin: .zero, size: img.size)
        if let cg = img.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
            cgCache[provider] = cg
            return cg
        }
        return nil
    }
}

/// Renders the official bundled logo for each supported AI coding provider.
struct ProviderBrandIcon: View {
    let provider: AgentProvider
    var size: CGFloat = 16

    var body: some View {
        Group {
            if let nsImage = ProviderLogoStore.image(for: provider) {
                Image(nsImage: nsImage)
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
                    .aspectRatio(contentMode: .fit)
            } else {
                Text(String(provider.displayName.prefix(1)))
                    .font(.system(size: size * 0.65, weight: .bold, design: .rounded))
                    .foregroundStyle(TewTheme.providerColor(for: provider))
            }
        }
        .frame(width: size, height: size)
    }
}

/// Rounded square brand badge carrying the official logo on a subtle brand-tinted tile.
struct ProviderBrandBadge: View {
    let provider: AgentProvider
    var size: CGFloat = 26

    var body: some View {
        let brand = TewTheme.providerColor(for: provider)
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(brand.opacity(0.14))
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .strokeBorder(brand.opacity(0.30), lineWidth: 1)
                )
            ProviderBrandIcon(provider: provider, size: size * 0.62)
        }
        .frame(width: size, height: size)
    }
}

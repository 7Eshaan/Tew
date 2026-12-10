import AppKit
@preconcurrency import AVFoundation
import CoreGraphics
import ImageIO
import QuartzCore
import SwiftUI
import TewCore
import UniformTypeIdentifiers

struct ShareCardData: Sendable {
    let petName: String
    let spriteSelection: SpriteSelection
    let averageWPM: Double?
    let peakWPM: Double?
    let keystrokesToday: Int
    let agentSecondsToday: TimeInterval
    let streakDays: Int
    let downloadURLString: String

    var formattedAvgWPM: String {
        averageWPM.map { "\(Int(round($0)))" } ?? "—"
    }

    var formattedPeakWPM: String {
        peakWPM.map { "\(Int(round($0)))" } ?? "—"
    }

    var formattedKeystrokes: String {
        keystrokesToday > 0 ? keystrokesToday.formatted() : "Fresh"
    }

    var formattedAgentTime: String {
        guard agentSecondsToday >= 60 else {
            return agentSecondsToday >= 1 ? "\(Int(agentSecondsToday))s" : "—"
        }
        let hours = agentSecondsToday / 3600.0
        if hours >= 1.0 {
            return String(format: "%.1fh", hours)
        }
        return "\(Int(round(agentSecondsToday / 60.0)))m"
    }

    var xPostDraftURL: URL? {
        var parts: [String] = []
        if let avg = averageWPM {
            parts.append("\(Int(round(avg))) WPM avg")
        }
        if let peak = peakWPM {
            parts.append("\(Int(round(peak))) WPM peak")
        }
        if keystrokesToday > 0 {
            parts.append("\(keystrokesToday.formatted()) keystrokes")
        }
        if agentSecondsToday >= 60 {
            parts.append("\(formattedAgentTime) with AI agents")
        }
        let summary = parts.isEmpty ? "Coding with \(petName)" : "Today with \(petName): " + parts.joined(separator: " · ")
        let text = "\(summary) — meet Tew, a tiny native macOS menu bar pet\n\(downloadURLString)"
        var comps = URLComponents(string: "https://x.com/intent/tweet")
        comps?.queryItems = [URLQueryItem(name: "text", value: text)]
        return comps?.url
    }
}

/// Renders a crisp static CGImage snapshot of the current sprite for Share Card & GIF/MP4 export.
@MainActor
enum PetSnapshotRenderer {
    static func renderPetImage(
        selection: SpriteSelection,
        size: CGSize = CGSize(width: 220, height: 165),
        scale: CGFloat = 2.0,
        snapshot: PetRenderSnapshot? = nil
    ) -> NSImage {
        let renderer = PetLayerRenderer(size: size, scale: scale, style: .fullColor)
        renderer.setSpriteSelection(selection)
        if let snap = snapshot {
            renderer.render(snapshot: snap)
        } else {
            let sm = PetStateMachine(now: 0)
            sm.triggerNewPersonalBest(at: 0.2)
            _ = sm.step(at: 0.35)
            let snap = sm.step(at: 0.45)
            renderer.render(snapshot: snap)
        }

        let pw = Int(size.width * scale)
        let ph = Int(size.height * scale)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: pw,
            height: ph,
            bitsPerComponent: 8,
            bytesPerRow: pw * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return NSImage(size: size)
        }
        ctx.scaleBy(x: scale, y: scale)
        renderer.rootLayer.render(in: ctx)
        guard let cg = ctx.makeImage() else { return NSImage(size: size) }
        return NSImage(cgImage: cg, size: size)
    }

    /// Exports a smooth looping animated GIF of the pet typing (60 frames @ 24fps = 2.5s loop).
    static func exportTypingGIF(
        selection: SpriteSelection,
        to destinationURL: URL,
        size: CGSize = CGSize(width: 340, height: 220),
        scale: CGFloat = 2.0
    ) throws {
        let fps = 24.0
        let frameCount = 60
        let frameDelay = 1.0 / fps

        guard let dest = CGImageDestinationCreateWithURL(
            destinationURL as CFURL,
            UTType.gif.identifier as CFString,
            frameCount,
            nil
        ) else {
            throw NSError(domain: "TewExport", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to initialize GIF encoder."])
        }

        let gifProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary
        CGImageDestinationSetProperties(dest, gifProps)

        let frameProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: frameDelay]] as CFDictionary

        let renderer = PetLayerRenderer(size: size, scale: scale, style: .fullColor)
        renderer.setSpriteSelection(selection)
        let sm = PetStateMachine(now: 0)
        sm.manualSliderWPM = 96.0

        let pw = Int(size.width * scale)
        let ph = Int(size.height * scale)
        let cs = CGColorSpaceCreateDeviceRGB()

        for i in 0..<frameCount {
            let t = Double(i) * frameDelay
            if i == 36 {
                sm.triggerNewPersonalBest(at: t)
            }
            let snap = sm.step(at: t)
            renderer.render(snapshot: snap)

            guard let ctx = CGContext(
                data: nil,
                width: pw,
                height: ph,
                bitsPerComponent: 8,
                bytesPerRow: pw * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { continue }

            // Soft cream background card for crisp GIF palette
            ctx.setFillColor(NSColor(srgbRed: 0.97, green: 0.98, blue: 0.96, alpha: 1.0).cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: pw, height: ph))
            ctx.scaleBy(x: scale, y: scale)
            renderer.rootLayer.render(in: ctx)
            if let cg = ctx.makeImage() {
                CGImageDestinationAddImage(dest, cg, frameProps)
            }
        }

        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "TewExport", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize GIF file."])
        }
    }

    /// Exports a crisp 1080x720 H.264 MP4 video of the pet typing (3.0s @ 30fps).
    static func exportTypingVideo(
        selection: SpriteSelection,
        petName: String,
        to destinationURL: URL
    ) async throws {
        try? FileManager.default.removeItem(at: destinationURL)
        let width = 720
        let height = 480
        let fps: Int32 = 30
        let totalFrames = 90

        let writer = try AVAssetWriter(outputURL: destinationURL, fileType: .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false

        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attrs)
        writer.add(input)

        guard writer.startWriting() else {
            throw writer.error ?? NSError(domain: "TewExport", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to start MP4 writer."])
        }
        writer.startSession(atSourceTime: .zero)

        let renderer = PetLayerRenderer(size: CGSize(width: 360, height: 240), scale: 2.0, style: .fullColor)
        renderer.setSpriteSelection(selection)
        let sm = PetStateMachine(now: 0)
        sm.manualSliderWPM = 108.0
        let cs = CGColorSpaceCreateDeviceRGB()

        for frameIdx in 0..<totalFrames {
            while !input.isReadyForMoreMediaData {
                try? await Task.sleep(for: .milliseconds(5))
            }

            let t = Double(frameIdx) / Double(fps)
            if frameIdx == 45 {
                sm.triggerNewPersonalBest(at: t)
            }
            let snap = sm.step(at: t)
            renderer.render(snapshot: snap)

            guard let pool = adaptor.pixelBufferPool else { continue }
            var pixelBufferOut: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixelBufferOut)
            guard let px = pixelBufferOut else { continue }

            CVPixelBufferLockBaseAddress(px, [])
            if let base = CVPixelBufferGetBaseAddress(px),
               let ctx = CGContext(
                data: base,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(px),
                space: cs,
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
               ) {
                ctx.setFillColor(NSColor(srgbRed: 0.96, green: 0.98, blue: 0.95, alpha: 1.0).cgColor)
                ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

                ctx.saveGState()
                ctx.scaleBy(x: 2.0, y: 2.0)
                renderer.rootLayer.render(in: ctx)
                ctx.restoreGState()
            }
            CVPixelBufferUnlockBaseAddress(px, [])

            let pts = CMTime(value: CMTimeValue(frameIdx), timescale: fps)
            adaptor.append(px, withPresentationTime: pts)
        }

        input.markAsFinished()
        await writer.finishWriting()
        if writer.status == .failed {
            throw writer.error ?? NSError(domain: "TewExport", code: 4, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize MP4 video."])
        }
    }
}

struct ShareCardCanvas: View {
    let data: ShareCardData
    let petImage: NSImage

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.95, green: 0.98, blue: 0.94),
                    Color(red: 0.91, green: 0.96, blue: 0.98)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 16) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(Color.white.opacity(0.92))
                            .shadow(color: .black.opacity(0.06), radius: 10, y: 4)
                        Image(nsImage: petImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .padding(12)
                    }
                    .frame(width: 150, height: 118)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(data.petName)
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .foregroundStyle(Color(red: 0.11, green: 0.16, blue: 0.14))
                        Text("My macOS coding companion")
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(Color(red: 0.34, green: 0.42, blue: 0.39))

                        if data.streakDays > 0 {
                            Text("\(data.streakDays)-day streak")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color(red: 0.22, green: 0.72, blue: 0.42).opacity(0.16)))
                                .foregroundStyle(Color(red: 0.11, green: 0.48, blue: 0.26))
                        }
                    }
                    Spacer()
                }

                HStack(spacing: 12) {
                    ShareStatBox(label: "Average WPM", value: data.formattedAvgWPM)
                    ShareStatBox(label: "Peak WPM", value: data.formattedPeakWPM)
                    ShareStatBox(label: "Keystrokes", value: data.formattedKeystrokes)
                    ShareStatBox(label: "Agent Hours", value: data.formattedAgentTime)
                }

                HStack {
                    Text("Tew")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(red: 0.13, green: 0.19, blue: 0.16))
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text(data.downloadURLString)
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color(red: 0.26, green: 0.36, blue: 0.33))
                    Spacer()
                    Text("100% private · stays on Mac")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Color(red: 0.38, green: 0.45, blue: 0.42))
                }
            }
            .padding(28)
        }
        .frame(width: 640, height: 340)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

private struct ShareStatBox: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(Color(red: 0.38, green: 0.45, blue: 0.42))
            Text(value)
                .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(Color(red: 0.11, green: 0.16, blue: 0.14))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.88))
        )
    }
}

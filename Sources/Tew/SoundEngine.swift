@preconcurrency import AVFoundation
import Foundation
import os
import TewCore

enum CustomSoundImportError: Error, LocalizedError {
    case unsupportedFormat
    case tooLong(Double)
    case decodeFailed

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat: "Please choose a short WAV, AIFF, CAF, M4A, or MP3 clip."
        case .tooLong(let sec): String(format: "Audio clip is %.1fs; typing sounds must be 1.5s or shorter.", sec)
        case .decodeFailed: "Could not decode the selected audio file."
        }
    }
}

/// Low-latency sound engine using preloaded, pitch-varied AVAudioPCMBuffer variants
/// scheduled across a round-robin pool of AVAudioPlayerNodes.
@MainActor
final class SoundEngine: ObservableObject {
    @Published private(set) var lastImportError: String?

    var isEnabled: Bool = false { didSet { syncEngineState() } }
    var isMutedByMic: Bool = false { didSet { syncEngineState() } }
    var isSleeping: Bool = false { didSet { syncEngineState() } }
    var selectedPack: SoundPackID = .soft
    var volume: Double = 0.65 {
        didSet { engine.mainMixerNode.outputVolume = Float(max(0.0, min(1.0, volume))) }
    }
    var pitchVariationEnabled: Bool = true

    private let engine = AVAudioEngine()
    private let playerPool: [AVAudioPlayerNode] = (0..<6).map { _ in AVAudioPlayerNode() }
    private var nextPlayerIndex: Int = 0
    private var isEngineConfigured = false

    private let sampleRate: Double = 48_000.0
    private lazy var format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!

    // Pack -> array of slight pitch variations (e.g. -4%, -2%, 0%, +2%, +4%)
    private var packBuffers: [SoundPackID: [AVAudioPCMBuffer]] = [:]
    private var deleteVariants: [SoundPackID: AVAudioPCMBuffer] = [:]
    private var pitchVariantCursor: Int = 0

    init() {
        preloadBuiltInPacks()
        loadSavedCustomSoundIfPresent()
    }

    func shutdown() {
        if engine.isRunning {
            playerPool.forEach { $0.stop() }
            engine.stop()
        }
    }

    func playKeystroke(category: KeyCategory) {
        guard isEnabled, !isMutedByMic, !isSleeping else { return }
        ensureEngineRunning()
        guard engine.isRunning else { return }

        let activePack = (selectedPack == .custom && packBuffers[.custom] == nil) ? .soft : selectedPack
        let buffer: AVAudioPCMBuffer?

        if category == .delete, let delBuf = deleteVariants[activePack] {
            buffer = delBuf
        } else if let variants = packBuffers[activePack], !variants.isEmpty {
            if pitchVariationEnabled {
                // Pseudo-random non-repeating step across the 5 pre-pitched buffers
                pitchVariantCursor = (pitchVariantCursor + 2) % variants.count
                buffer = variants[pitchVariantCursor]
            } else {
                buffer = variants[variants.count / 2]
            }
        } else {
            buffer = nil
        }

        guard let buffer else { return }
        let node = playerPool[nextPlayerIndex]
        nextPlayerIndex = (nextPlayerIndex + 1) % playerPool.count
        if !node.isPlaying {
            node.play()
        }
        node.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
    }

    func previewPack(_ pack: SoundPackID) {
        ensureEngineRunning()
        guard engine.isRunning else { return }
        let targetPack = (pack == .custom && packBuffers[.custom] == nil) ? .soft : pack
        guard let buf = packBuffers[targetPack]?.dropFirst(2).first ?? packBuffers[targetPack]?.first else { return }
        let node = playerPool[nextPlayerIndex]
        nextPlayerIndex = (nextPlayerIndex + 1) % playerPool.count
        if !node.isPlaying { node.play() }
        node.scheduleBuffer(buf, at: nil, options: .interrupts, completionHandler: nil)
    }

    func importCustomSound(from sourceURL: URL) throws -> String {
        lastImportError = nil
        let allowed = Set(["wav", "aiff", "aif", "caf", "m4a", "mp3"])
        guard allowed.contains(sourceURL.pathExtension.lowercased()) else {
            throw CustomSoundImportError.unsupportedFormat
        }

        let audioFile = try AVAudioFile(forReading: sourceURL)
        let duration = Double(audioFile.length) / audioFile.fileFormat.sampleRate
        guard duration > 0 && duration <= 1.5 else {
            throw CustomSoundImportError.tooLong(duration)
        }

        guard let rawBuffer = AVAudioPCMBuffer(
            pcmFormat: audioFile.processingFormat,
            frameCapacity: AVAudioFrameCount(audioFile.length)
        ) else {
            throw CustomSoundImportError.decodeFailed
        }
        try audioFile.read(into: rawBuffer)

        guard let converted = convertToEngineFormat(rawBuffer) else {
            throw CustomSoundImportError.decodeFailed
        }

        let destName = "custom_key.\(sourceURL.pathExtension.lowercased())"
        let destURL = TewStorage.customSoundsDirectory().appendingPathComponent(destName)
        try? FileManager.default.removeItem(at: destURL)
        try FileManager.default.copyItem(at: sourceURL, to: destURL)

        installCustomBuffer(converted)
        return sourceURL.lastPathComponent
    }

    // MARK: - Private Audio Graph & Preloading

    private func configureEngineIfNeeded() {
        guard !isEngineConfigured else { return }
        isEngineConfigured = true
        for node in playerPool {
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
        }
        engine.mainMixerNode.outputVolume = Float(max(0.0, min(1.0, volume)))
    }

    private func ensureEngineRunning() {
        configureEngineIfNeeded()
        if !engine.isRunning {
            do {
                try engine.start()
            } catch {
                return
            }
        }
    }

    private func syncEngineState() {
        let shouldRun = isEnabled && !isMutedByMic && !isSleeping
        if !shouldRun && engine.isRunning {
            playerPool.forEach { $0.stop() }
            engine.stop()
        }
    }

    private func loadSavedCustomSoundIfPresent() {
        let dir = TewStorage.customSoundsDirectory()
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil),
              let first = files.first(where: { $0.lastPathComponent.hasPrefix("custom_key.") }),
              let file = try? AVAudioFile(forReading: first),
              file.length > 0,
              Double(file.length) / file.fileFormat.sampleRate <= 1.5,
              let raw = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else {
            return
        }
        try? file.read(into: raw)
        if let converted = convertToEngineFormat(raw) {
            installCustomBuffer(converted)
        }
    }

    private func installCustomBuffer(_ base: AVAudioPCMBuffer) {
        let rates: [Double] = [0.95, 0.975, 1.0, 1.025, 1.05]
        packBuffers[.custom] = rates.compactMap { resample(base, rate: $0) }
        deleteVariants[.custom] = resample(base, rate: 0.86)
    }

    private func preloadBuiltInPacks() {
        let pitchRates: [Double] = [0.95, 0.975, 1.0, 1.025, 1.05]
        for pack in [SoundPackID.soft, .mechanical, .bubble, .wood] {
            let base = synthesizeBaseBuffer(for: pack)
            packBuffers[pack] = pitchRates.compactMap { resample(base, rate: $0) }
            deleteVariants[pack] = resample(base, rate: 0.85)
        }
    }

    private func synthesizeBaseBuffer(for pack: SoundPackID) -> AVAudioPCMBuffer {
        let duration: Double
        switch pack {
        case .soft: duration = 0.045
        case .mechanical: duration = 0.055
        case .bubble: duration = 0.055
        case .wood: duration = 0.060
        case .custom: duration = 0.045
        }

        let frames = Int(sampleRate * duration)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
        buffer.frameLength = AVAudioFrameCount(frames)

        let left = buffer.floatChannelData![0]
        let right = buffer.floatChannelData![1]

        var rngState: UInt64 = 0x5EED1234
        func nextNoise() -> Double {
            rngState = rngState &* 6364136223846793005 &+ 1442695040888963407
            let val = Double((rngState >> 32) & 0xFFFF) / 65535.0
            return val * 2.0 - 1.0
        }

        var lpState = 0.0
        var phaseA = 0.0
        var phaseB = 0.0

        for i in 0..<frames {
            let t = Double(i) / sampleRate
            let attack = min(1.0, t / 0.0012)
            let sample: Double

            switch pack {
            case .soft:
                // Warm felt-dampened thock
                let noise = nextNoise()
                lpState += (noise - lpState) * 0.14
                let body = sin(2.0 * .pi * 195.0 * t) * exp(-t / 0.012)
                sample = (lpState * exp(-t / 0.008) * 0.45 + body * 0.55) * attack * 0.65

            case .mechanical:
                // Crisp tactile click transient + housing resonance
                let click = nextNoise() * exp(-t / 0.0022) * 0.65
                let housing = sin(2.0 * .pi * 430.0 * t) * exp(-t / 0.014) * 0.40
                let topSnap = sin(2.0 * .pi * 2400.0 * t) * exp(-t / 0.0025) * 0.30
                sample = (click + housing + topSnap) * attack * 0.65

            case .bubble:
                // Playful upward pitch chirp
                let freq = 340.0 + (t / duration) * 420.0
                phaseA += 2.0 * .pi * freq / sampleRate
                let env = exp(-t / 0.016) * attack
                sample = sin(phaseA) * env * 0.55

            case .wood:
                // Warm marimba / bamboo tap (two modal partials)
                phaseA += 2.0 * .pi * 540.0 / sampleRate
                phaseB += 2.0 * .pi * 1210.0 / sampleRate
                let mallet = nextNoise() * exp(-t / 0.0015) * 0.25
                let tone = sin(phaseA) * exp(-t / 0.016) * 0.6 + sin(phaseB) * exp(-t / 0.007) * 0.25
                sample = (mallet + tone) * attack * 0.65

            case .custom:
                sample = 0
            }

            let clipped = Float(max(-0.95, min(0.95, sample)))
            left[i] = clipped
            right[i] = clipped
        }

        return buffer
    }

    private func convertToEngineFormat(_ source: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if source.format == format {
            return source
        }
        guard let converter = AVAudioConverter(from: source.format, to: format) else {
            return nil
        }
        let ratio = sampleRate / source.format.sampleRate
        let outFrames = AVAudioFrameCount(ceil(Double(source.frameLength) * ratio)) + 16
        guard let outBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: outFrames) else {
            return nil
        }

        let consumed = OSAllocatedUnfairLock(initialState: false)
        var error: NSError?
        converter.convert(to: outBuffer, error: &error) { _, outStatus in
            let alreadyConsumed = consumed.withLock { state -> Bool in
                if state { return true }
                state = true
                return false
            }
            if alreadyConsumed {
                outStatus.pointee = .endOfStream
                return nil
            }
            outStatus.pointee = .haveData
            return source
        }
        if error != nil || outBuffer.frameLength == 0 {
            return nil
        }
        return outBuffer
    }

    private func resample(_ source: AVAudioPCMBuffer, rate: Double) -> AVAudioPCMBuffer? {
        let srcFrames = Int(source.frameLength)
        guard srcFrames > 2,
              let srcL = source.floatChannelData?[0],
              let srcR = source.floatChannelData?[min(1, Int(source.format.channelCount) - 1)] else {
            return nil
        }

        let dstFrames = max(2, Int(Double(srcFrames) / rate))
        guard let dst = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(dstFrames)) else {
            return nil
        }
        dst.frameLength = AVAudioFrameCount(dstFrames)
        let dstL = dst.floatChannelData![0]
        let dstR = dst.floatChannelData![1]

        for i in 0..<dstFrames {
            let srcPos = Double(i) * rate
            let idx = Int(srcPos)
            let frac = Float(srcPos - Double(idx))
            let nextIdx = min(srcFrames - 1, idx + 1)
            let clampedIdx = min(srcFrames - 1, idx)
            dstL[i] = srcL[clampedIdx] * (1 - frac) + srcL[nextIdx] * frac
            dstR[i] = srcR[clampedIdx] * (1 - frac) + srcR[nextIdx] * frac
        }
        return dst
    }
}

import AppKit
import Foundation
import QuartzCore

enum BenchmarkMode: String, CaseIterable, Identifiable, Sendable {
    case idle = "Idle (0 timers)"
    case imageSwap60Hz = "NSImage Swap (60Hz DisplayLink)"
    case caLayerDisplayLink = "CALayer Transform (60Hz DisplayLink)"
    case caNativeAnimations = "Core Animation Keyframes (0 App Timers)"

    var id: String { rawValue }

    var cliKey: String {
        switch self {
        case .idle: "idle"
        case .imageSwap60Hz: "image_swap"
        case .caLayerDisplayLink: "ca_displaylink"
        case .caNativeAnimations: "ca_native"
        }
    }
}

struct BenchmarkResult: Sendable {
    let mode: BenchmarkMode
    let durationSeconds: Double
    let appCPUPercent: Double
    let memoryMB: Double
    let frameCallbacks: Int
}

@MainActor
final class StatusBarBenchmarkController: NSObject {
    let statusItem: NSStatusItem
    private(set) var currentMode: BenchmarkMode = .idle
    private var displayLink: CADisplayLink?
    private var preRenderedFrames: [NSImage] = []
    private var frameIndex: Int = 0
    private var frameCallbackCount: Int = 0

    // Core Animation layer hierarchy hosted directly on statusItem.button.layer
    private var petRootLayer: CALayer?
    private var bodyLayer: CAShapeLayer?
    private var leftPawLayer: CAShapeLayer?
    private var rightPawLayer: CAShapeLayer?
    private var tuftLayer: CAShapeLayer?
    private var leftEyeLayer: CAShapeLayer?
    private var rightEyeLayer: CAShapeLayer?
    private var animPhase: Double = 0

    override init() {
        self.statusItem = NSStatusBar.system.statusItem(withLength: 32)
        super.init()
        preRenderedFrames = Self.buildPreRenderedFrames(count: 60)
        if let button = statusItem.button {
            button.imagePosition = .imageOnly
            button.title = ""
            button.toolTip = "Tew Step 0 Spike"
        }
        setMode(.idle)
    }

    func setMode(_ mode: BenchmarkMode) {
        stopAll()
        currentMode = mode
        frameCallbackCount = 0
        animPhase = 0

        guard let button = statusItem.button else { return }

        switch mode {
        case .idle:
            removeCALayers(from: button)
            button.image = preRenderedFrames.first
        case .imageSwap60Hz:
            removeCALayers(from: button)
            button.image = preRenderedFrames.first
            startDisplayLink(on: button)
        case .caLayerDisplayLink:
            button.image = nil
            installCALayers(on: button)
            startDisplayLink(on: button)
        case .caNativeAnimations:
            button.image = nil
            installCALayers(on: button)
            attachNativeCAAnimations()
        }
    }

    func runTimedBenchmark(mode: BenchmarkMode, durationSeconds: TimeInterval = 5.0) async -> BenchmarkResult {
        setMode(mode)
        // 0.75s warmup so initial layer upload / frame caches settle
        try? await Task.sleep(for: .milliseconds(750))
        frameCallbackCount = 0
        let start = ProcessMetrics.capture()
        try? await Task.sleep(for: .seconds(durationSeconds))
        let end = ProcessMetrics.capture()
        let callbacks = frameCallbackCount

        return BenchmarkResult(
            mode: mode,
            durationSeconds: Double(end.timestampNs - start.timestampNs) / 1_000_000_000.0,
            appCPUPercent: ProcessMetrics.cpuPercent(from: start, to: end),
            memoryMB: end.memoryMB,
            frameCallbacks: callbacks
        )
    }

    private func stopAll() {
        displayLink?.invalidate()
        displayLink = nil
        petRootLayer?.removeAllAnimations()
        bodyLayer?.removeAllAnimations()
        leftPawLayer?.removeAllAnimations()
        rightPawLayer?.removeAllAnimations()
        tuftLayer?.removeAllAnimations()
    }

    private func startDisplayLink(on button: NSStatusBarButton) {
        let link = button.displayLink(target: self, selector: #selector(onDisplayLink(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func onDisplayLink(_ link: CADisplayLink) {
        frameCallbackCount += 1
        guard let button = statusItem.button else { return }

        switch currentMode {
        case .imageSwap60Hz:
            frameIndex = (frameIndex + 1) % preRenderedFrames.count
            button.image = preRenderedFrames[frameIndex]

        case .caLayerDisplayLink:
            animPhase += 0.22
            let leftTap = max(0, sin(animPhase))
            let rightTap = max(0, sin(animPhase + .pi))
            let squash = 1.0 - 0.06 * (leftTap + rightTap)

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            bodyLayer?.transform = CATransform3DMakeScale(1.0 + (1.0 - squash) * 0.5, squash, 1.0)
            leftPawLayer?.transform = CATransform3DMakeTranslation(0, CGFloat(-leftTap * 3.5), 0)
            rightPawLayer?.transform = CATransform3DMakeTranslation(0, CGFloat(-rightTap * 3.5), 0)
            tuftLayer?.transform = CATransform3DMakeRotation(CGFloat(sin(animPhase * 0.7) * 0.22), 0, 0, 1)
            CATransaction.commit()

        case .idle, .caNativeAnimations:
            break
        }
    }

    private func removeCALayers(from button: NSStatusBarButton) {
        petRootLayer?.removeFromSuperlayer()
        petRootLayer = nil
        bodyLayer = nil
        leftPawLayer = nil
        rightPawLayer = nil
        tuftLayer = nil
        leftEyeLayer = nil
        rightEyeLayer = nil
        _ = button
    }

    private func installCALayers(on button: NSStatusBarButton) {
        if petRootLayer != nil { return }
        button.wantsLayer = true
        guard let hostLayer = button.layer else { return }

        let bounds = button.bounds
        let size = NSSize(width: max(bounds.width, 32), height: max(bounds.height, 22))
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: size)
        root.isGeometryFlipped = false
        root.contentsScale = button.window?.backingScaleFactor ?? 2.0

        let inkColor = NSColor.labelColor.cgColor
        let scale = root.contentsScale

        // Body: small round blob centered near bottom
        let body = CAShapeLayer()
        body.contentsScale = scale
        body.bounds = CGRect(x: 0, y: 0, width: 18, height: 14)
        body.position = CGPoint(x: size.width * 0.5, y: size.height * 0.45)
        body.path = CGPath(roundedRect: CGRect(x: 0, y: 0, width: 18, height: 14), cornerWidth: 7, cornerHeight: 6, transform: nil)
        body.fillColor = NSColor.clear.cgColor
        body.strokeColor = inkColor
        body.lineWidth = 1.6

        // Eyes
        let eyeL = CAShapeLayer()
        eyeL.contentsScale = scale
        eyeL.path = CGPath(ellipseIn: CGRect(x: 4.5, y: 6.5, width: 2.3, height: 2.8), transform: nil)
        eyeL.fillColor = inkColor

        let eyeR = CAShapeLayer()
        eyeR.contentsScale = scale
        eyeR.path = CGPath(ellipseIn: CGRect(x: 11.2, y: 6.5, width: 2.3, height: 2.8), transform: nil)
        eyeR.fillColor = inkColor

        body.addSublayer(eyeL)
        body.addSublayer(eyeR)

        // Tuft on top of head
        let tuft = CAShapeLayer()
        tuft.contentsScale = scale
        tuft.bounds = CGRect(x: 0, y: 0, width: 6, height: 6)
        tuft.anchorPoint = CGPoint(x: 0.5, y: 0.0)
        tuft.position = CGPoint(x: size.width * 0.5, y: size.height * 0.45 + 6.5)
        let tuftPath = CGMutablePath()
        tuftPath.move(to: CGPoint(x: 3, y: 0))
        tuftPath.addQuadCurve(to: CGPoint(x: 5, y: 5.5), control: CGPoint(x: 0.5, y: 3.5))
        tuftPath.addQuadCurve(to: CGPoint(x: 3, y: 0), control: CGPoint(x: 6, y: 2.5))
        tuft.path = tuftPath
        tuft.fillColor = inkColor

        // Left & right tiny paws
        let pawL = CAShapeLayer()
        pawL.contentsScale = scale
        pawL.bounds = CGRect(x: 0, y: 0, width: 5, height: 4)
        pawL.position = CGPoint(x: size.width * 0.5 - 6.5, y: size.height * 0.45 - 5.5)
        pawL.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: 5, height: 4), transform: nil)
        pawL.fillColor = inkColor

        let pawR = CAShapeLayer()
        pawR.contentsScale = scale
        pawR.bounds = CGRect(x: 0, y: 0, width: 5, height: 4)
        pawR.position = CGPoint(x: size.width * 0.5 + 6.5, y: size.height * 0.45 - 5.5)
        pawR.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: 5, height: 4), transform: nil)
        pawR.fillColor = inkColor

        root.addSublayer(body)
        root.addSublayer(tuft)
        root.addSublayer(pawL)
        root.addSublayer(pawR)
        hostLayer.addSublayer(root)

        petRootLayer = root
        bodyLayer = body
        leftPawLayer = pawL
        rightPawLayer = pawR
        tuftLayer = tuft
        leftEyeLayer = eyeL
        rightEyeLayer = eyeR
    }

    private func attachNativeCAAnimations() {
        let tapPeriod: CFTimeInterval = 0.24

        let pawAnimL = CAKeyframeAnimation(keyPath: "transform.translation.y")
        pawAnimL.values = [0.0, -3.5, 0.0, 0.0]
        pawAnimL.keyTimes = [0.0, 0.25, 0.5, 1.0]
        pawAnimL.duration = tapPeriod
        pawAnimL.repeatCount = .infinity
        leftPawLayer?.add(pawAnimL, forKey: "tap")

        let pawAnimR = CAKeyframeAnimation(keyPath: "transform.translation.y")
        pawAnimR.values = [0.0, 0.0, -3.5, 0.0]
        pawAnimR.keyTimes = [0.0, 0.5, 0.75, 1.0]
        pawAnimR.duration = tapPeriod
        pawAnimR.repeatCount = .infinity
        rightPawLayer?.add(pawAnimR, forKey: "tap")

        let squashAnim = CAKeyframeAnimation(keyPath: "transform.scale.y")
        squashAnim.values = [1.0, 0.92, 1.0, 0.92, 1.0]
        squashAnim.duration = tapPeriod
        squashAnim.repeatCount = .infinity
        bodyLayer?.add(squashAnim, forKey: "squash")

        let tuftAnim = CABasicAnimation(keyPath: "transform.rotation.z")
        tuftAnim.fromValue = -0.22
        tuftAnim.toValue = 0.22
        tuftAnim.duration = tapPeriod * 0.7
        tuftAnim.autoreverses = true
        tuftAnim.repeatCount = .infinity
        tuftAnim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        tuftLayer?.add(tuftAnim, forKey: "sway")
    }

    private static func buildPreRenderedFrames(count: Int) -> [NSImage] {
        (0..<count).map { index in
            let phase = (Double(index) / Double(count)) * (.pi * 2.0)
            let leftTap = max(0, sin(phase)) * 3.5
            let rightTap = max(0, sin(phase + .pi)) * 3.5

            let image = NSImage(size: NSSize(width: 28, height: 18), flipped: false) { _ in
                NSColor.black.setStroke()
                NSColor.black.setFill()

                let bodyRect = NSRect(x: 5, y: 2, width: 18, height: 12.5)
                let bodyPath = NSBezierPath(roundedRect: bodyRect, xRadius: 6.5, yRadius: 6.0)
                bodyPath.lineWidth = 1.6
                bodyPath.stroke()

                NSBezierPath(ovalIn: NSRect(x: 9.5, y: 8.0, width: 2.2, height: 2.6)).fill()
                NSBezierPath(ovalIn: NSRect(x: 16.3, y: 8.0, width: 2.2, height: 2.6)).fill()

                NSBezierPath(ovalIn: NSRect(x: 2.5, y: 1.0 + leftTap, width: 4.5, height: 3.5)).fill()
                NSBezierPath(ovalIn: NSRect(x: 21.0, y: 1.0 + rightTap, width: 4.5, height: 3.5)).fill()

                let tuftOffset = sin(phase) * 1.5
                let tuft = NSBezierPath()
                tuft.move(to: NSPoint(x: 14, y: 14.5))
                tuft.line(to: NSPoint(x: 14 + tuftOffset, y: 17.5))
                tuft.lineWidth = 1.6
                tuft.lineCapStyle = .round
                tuft.stroke()
                return true
            }
            image.isTemplate = true
            return image
        }
    }
}

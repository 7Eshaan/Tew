import AppKit
import CoreGraphics
import QuartzCore
import TewCore

enum PetRenderStyle: Sendable {
    case menuBarAdaptive
    case fullColor
}

/// Pure Core Animation vector & custom-frame renderer for Tew.
/// Used identically on NSStatusBarButton.layer (36x22) and SwiftUI NSViewRepresentable previews.
@MainActor
final class PetLayerRenderer {
    let rootLayer: CALayer
    private let style: PetRenderStyle
    private var canvasSize: CGSize
    private var isDarkAppearance: Bool = false

    private var selection: SpriteSelection = .builtIn(.sprout)
    private var loadedFrames: [String: CGImage] = [:]

    // Scene hierarchy
    private let characterContainer = CALayer()
    private let customFrameLayer = CALayer()

    private let bodyLayer = CAShapeLayer()
    private let blushLeftLayer = CAShapeLayer()
    private let blushRightLayer = CAShapeLayer()
    private let mouthLayer = CAShapeLayer()

    private let leftEyeContainer = CALayer()
    private let rightEyeContainer = CALayer()
    private let leftEyeSclera = CAShapeLayer()
    private let rightEyeSclera = CAShapeLayer()
    private let leftPupil = CAShapeLayer()
    private let rightPupil = CAShapeLayer()
    private let leftClosedEye = CAShapeLayer()
    private let rightClosedEye = CAShapeLayer()
    private let leftHappyEye = CAShapeLayer()
    private let rightHappyEye = CAShapeLayer()

    private let tuftLayer = CAShapeLayer()
    private let tuftVeinLayer = CAShapeLayer()

    private let leftPawLayer = CAShapeLayer()
    private let rightPawLayer = CAShapeLayer()
    private let leftPawBlur = CAShapeLayer()
    private let rightPawBlur = CAShapeLayer()

    private let sweatLayer = CAShapeLayer()
    private let laptopBaseLayer = CAShapeLayer()
    private let laptopScreenLayer = CAShapeLayer()
    private let amberDotLayer = CAShapeLayer()
    private let zLayers: [CATextLayer] = [CATextLayer(), CATextLayer(), CATextLayer()]
    private let sparkLayers: [CAShapeLayer] = (0..<4).map { _ in CAShapeLayer() }

    private var nativeSleepAnimated = false

    init(size: CGSize, scale: CGFloat, style: PetRenderStyle) {
        self.canvasSize = size
        self.style = style
        self.rootLayer = CALayer()
        rootLayer.frame = CGRect(origin: .zero, size: size)
        rootLayer.isGeometryFlipped = false
        rootLayer.contentsScale = scale
        isDarkAppearance = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua

        buildHierarchy(scale: scale)
        layoutGeometry()
        applyColors(isDark: isDarkAppearance)
    }

    func setSpriteSelection(_ newSelection: SpriteSelection) {
        guard newSelection != selection else { return }
        selection = newSelection
        loadedFrames.removeAll()

        if case .custom(let pack) = newSelection, pack.manifest.kind == .frames {
            for (key, url) in pack.resolvedFrameURLs {
                if let img = SpritePackManager.loadSafeCGImage(at: url) {
                    loadedFrames[key] = img
                }
            }
        }

        updateVectorVsFrameVisibility()
        layoutGeometry()
        applyColors(isDark: isDarkAppearance)
    }

    func updateLayout(size: CGSize, scale: CGFloat) {
        guard size != canvasSize || rootLayer.contentsScale != scale else { return }
        canvasSize = size
        rootLayer.frame = CGRect(origin: .zero, size: size)
        rootLayer.contentsScale = scale
        updateContentsScale(scale, on: rootLayer)
        layoutGeometry()
    }

    func applyAppearance(_ appearance: NSAppearance) {
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        isDarkAppearance = isDark
        applyColors(isDark: isDark)
    }

    /// Applies a `PetRenderSnapshot` with zero implicit CA animations (60Hz/30Hz active path).
    func render(snapshot: PetRenderSnapshot) {
        stopNativeSleepAnimation()

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let unit = min(canvasSize.width / 34.0, canvasSize.height / 22.0)

        // Body squash, stretch, bounce, and lean
        let offsetY = CGFloat(snapshot.bodyOffsetY) * 10.0 * unit
        let leanAngle = CGFloat(snapshot.bodyLean) * 0.16
        var bodyTransform = CATransform3DIdentity
        bodyTransform = CATransform3DTranslate(bodyTransform, 0, offsetY, 0)
        bodyTransform = CATransform3DRotate(bodyTransform, leanAngle, 0, 0, 1)
        bodyTransform = CATransform3DScale(bodyTransform, CGFloat(snapshot.scaleX), CGFloat(snapshot.scaleY), 1)
        characterContainer.transform = bodyTransform

        // If custom frame pack, pick matching safe CGImage frame
        if case .custom(let pack) = selection, pack.manifest.kind == .frames, let frames = pack.manifest.frames {
            let chosenKey: String
            if snapshot.sleepProgress > 0.5, let s = frames.sleep {
                chosenKey = s
            } else if snapshot.happySquint > 0.3 || snapshot.celebrationAmount > 0.3, let h = frames.happy {
                chosenKey = h
            } else if snapshot.pawBlurAmount > 0.4, let f = frames.frenzy {
                chosenKey = f
            } else if snapshot.leftPawPress > snapshot.rightPawPress && snapshot.leftPawPress > 0.25, let l = frames.tapLeft {
                chosenKey = l
            } else if snapshot.rightPawPress > 0.25, let r = frames.tapRight {
                chosenKey = r
            } else {
                chosenKey = frames.idle
            }
            customFrameLayer.contents = loadedFrames[chosenKey] ?? loadedFrames[frames.idle]
        }

        // Leaf tuft / crown spring lag
        tuftLayer.transform = CATransform3DMakeRotation(CGFloat(snapshot.tuftAngle), 0, 0, 1)

        // Left & right paw strikes (or cheerful wave when agent needs you!)
        let pawStroke = 3.6 * unit
        let leftLift = CGFloat(snapshot.leftPawPress) * pawStroke
        let rightLift = CGFloat(snapshot.rightPawPress) * pawStroke
        leftPawLayer.transform = CATransform3DMakeTranslation(0, -leftLift * 0.65 + (leftLift > 0 ? 1.2 * unit : 0), 0)
        if snapshot.agentWaveAmount > 0.1 {
            let waveAngle = CGFloat(sin(snapshot.sparkPhase * 9.0) * 0.45 * snapshot.agentWaveAmount)
            let liftUp = CGFloat(snapshot.agentWaveAmount) * 6.5 * unit
            var wt = CATransform3DMakeTranslation(CGFloat(snapshot.agentWaveAmount) * 1.2 * unit, liftUp, 0)
            wt = CATransform3DRotate(wt, waveAngle, 0, 0, 1)
            rightPawLayer.transform = wt
        } else {
            rightPawLayer.transform = CATransform3DMakeTranslation(0, -rightLift * 0.65 + (rightLift > 0 ? 1.2 * unit : 0), 0)
        }

        // Tiny laptop when AI agent is working
        let laptopAlpha = Float(snapshot.agentLaptopAmount)
        laptopBaseLayer.opacity = laptopAlpha
        laptopScreenLayer.opacity = laptopAlpha
        if laptopAlpha > 0.02 {
            let screenPulse = CGFloat(0.95 + 0.05 * sin(snapshot.sparkPhase * 6.0))
            laptopScreenLayer.transform = CATransform3DMakeScale(1, screenPulse, 1)
        }

        // Amber dot when AI agent needs user attention
        let dotAlpha = Float(snapshot.amberDotAmount)
        if dotAlpha > 0.02 {
            let pulse = Float(0.75 + 0.25 * sin(snapshot.sparkPhase * 5.0))
            amberDotLayer.opacity = dotAlpha * pulse
        } else {
            amberDotLayer.opacity = 0
        }

        let blurAlpha = Float(snapshot.pawBlurAmount)
        leftPawBlur.opacity = blurAlpha * (0.45 + 0.55 * Float(abs(sin(snapshot.sparkPhase * 22.0))))
        rightPawBlur.opacity = blurAlpha * (0.45 + 0.55 * Float(abs(cos(snapshot.sparkPhase * 22.0))))

        let openFactor = snapshot.eyeOpenness
        let happyFactor = snapshot.happySquint
        let sleepFactor = snapshot.sleepProgress

        let showHappy = Float(max(0, min(1, happyFactor * 1.4)))
        let showClosed = Float(max(0, min(1, (1.0 - openFactor) * (1.0 - happyFactor))))
        let showOpen = Float(max(0, min(1, openFactor * (1.0 - happyFactor))))

        leftEyeSclera.opacity = showOpen
        rightEyeSclera.opacity = showOpen
        leftPupil.opacity = showOpen
        rightPupil.opacity = showOpen

        let eyeScaleY = CGFloat(max(0.12, openFactor))
        leftEyeContainer.transform = CATransform3DMakeScale(1, eyeScaleY, 1)
        rightEyeContainer.transform = CATransform3DMakeScale(1, eyeScaleY, 1)

        let glanceShift = CGFloat(snapshot.eyeGlanceX) * 0.9 * unit
        leftPupil.transform = CATransform3DMakeTranslation(glanceShift, 0, 0)
        rightPupil.transform = CATransform3DMakeTranslation(glanceShift, 0, 0)

        leftClosedEye.opacity = showClosed
        rightClosedEye.opacity = showClosed
        leftHappyEye.opacity = showHappy
        rightHappyEye.opacity = showHappy

        let blushOpacity = Float(max(happyFactor, snapshot.intensity * 0.25)) * (1.0 - Float(sleepFactor))
        blushLeftLayer.opacity = min(0.85, blushOpacity)
        blushRightLayer.opacity = min(0.85, blushOpacity)

        let mouthOpen = max(snapshot.yawnAmount, snapshot.windedAmount * (0.55 + 0.35 * abs(sin(snapshot.sparkPhase * 7.0))))
        mouthLayer.opacity = Float(min(1.0, mouthOpen * 1.3))
        let mScale = CGFloat(0.4 + 0.85 * mouthOpen)
        mouthLayer.transform = CATransform3DMakeScale(mScale, mScale, 1)

        let sweatOp = Float(snapshot.sweatAmount)
        sweatLayer.opacity = sweatOp
        if sweatOp > 0.01 {
            let dropCycle = (snapshot.sparkPhase * 1.4).truncatingRemainder(dividingBy: 1.0)
            sweatLayer.transform = CATransform3DMakeTranslation(0, CGFloat(-dropCycle * 2.5 * unit), 0)
        }

        updateSleepZs(opacity: Float(sleepFactor), phase: snapshot.sleepZPhase, unit: unit)

        let sparkStrength = max(snapshot.pawBlurAmount * 0.85, snapshot.celebrationAmount)
        updateSparks(strength: Float(sparkStrength), phase: snapshot.sparkPhase, unit: unit, isCelebration: snapshot.celebrationAmount > 0.2)

        CATransaction.commit()
    }

    /// Attaches ultra-low-power native Core Animation keyframes while asleep (0 app timers!).
    func startNativeSleepAnimation(reduceMotion: Bool) {
        guard !nativeSleepAnimated else { return }
        nativeSleepAnimated = true

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        leftPawBlur.opacity = 0
        rightPawBlur.opacity = 0
        sweatLayer.opacity = 0
        mouthLayer.opacity = 0
        blushLeftLayer.opacity = 0
        blushRightLayer.opacity = 0
        leftEyeSclera.opacity = 0
        rightEyeSclera.opacity = 0
        leftPupil.opacity = 0
        rightPupil.opacity = 0
        leftHappyEye.opacity = 0
        rightHappyEye.opacity = 0
        leftClosedEye.opacity = 1
        rightClosedEye.opacity = 1
        laptopBaseLayer.opacity = 0
        laptopScreenLayer.opacity = 0
        amberDotLayer.opacity = 0
        sparkLayers.forEach { $0.opacity = 0 }

        if case .custom(let pack) = selection, pack.manifest.kind == .frames, let frames = pack.manifest.frames {
            let key = frames.sleep ?? frames.idle
            customFrameLayer.contents = loadedFrames[key] ?? loadedFrames[frames.idle]
        }
        CATransaction.commit()

        guard !reduceMotion else {
            for (idx, z) in zLayers.enumerated() {
                z.opacity = idx == 0 ? 0.75 : 0.0
            }
            return
        }

        let breath = CAKeyframeAnimation(keyPath: "transform.scale.y")
        breath.values = [0.90, 0.94, 0.90]
        breath.duration = 3.2
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        characterContainer.add(breath, forKey: "sleepBreath")

        let unit = min(canvasSize.width / 34.0, canvasSize.height / 22.0)
        for (idx, z) in zLayers.enumerated() {
            let delay = Double(idx) * 0.95
            let driftY = CABasicAnimation(keyPath: "transform.translation.y")
            driftY.fromValue = 0
            driftY.toValue = 7.5 * unit
            driftY.duration = 2.85
            driftY.beginTime = CACurrentMediaTime() + delay
            driftY.repeatCount = .infinity

            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0.0, 0.85, 0.75, 0.0]
            fade.keyTimes = [0.0, 0.25, 0.7, 1.0]
            fade.duration = 2.85
            fade.beginTime = CACurrentMediaTime() + delay
            fade.repeatCount = .infinity

            z.add(driftY, forKey: "zDrift")
            z.add(fade, forKey: "zFade")
        }
    }

    func stopNativeSleepAnimation() {
        guard nativeSleepAnimated else { return }
        nativeSleepAnimated = false
        characterContainer.removeAnimation(forKey: "sleepBreath")
        for z in zLayers {
            z.removeAnimation(forKey: "zDrift")
            z.removeAnimation(forKey: "zFade")
        }
    }

    // MARK: - Private Setup

    private func buildHierarchy(scale: CGFloat) {
        rootLayer.addSublayer(characterContainer)

        customFrameLayer.contentsGravity = .resizeAspect
        customFrameLayer.isHidden = true
        characterContainer.addSublayer(customFrameLayer)

        characterContainer.addSublayer(tuftLayer)
        tuftLayer.addSublayer(tuftVeinLayer)

        characterContainer.addSublayer(bodyLayer)
        characterContainer.addSublayer(blushLeftLayer)
        characterContainer.addSublayer(blushRightLayer)
        characterContainer.addSublayer(mouthLayer)

        characterContainer.addSublayer(leftEyeContainer)
        characterContainer.addSublayer(rightEyeContainer)
        leftEyeContainer.addSublayer(leftEyeSclera)
        leftEyeContainer.addSublayer(leftPupil)
        rightEyeContainer.addSublayer(rightEyeSclera)
        rightEyeContainer.addSublayer(rightPupil)

        characterContainer.addSublayer(leftClosedEye)
        characterContainer.addSublayer(rightClosedEye)
        characterContainer.addSublayer(leftHappyEye)
        characterContainer.addSublayer(rightHappyEye)

        rootLayer.addSublayer(laptopScreenLayer)
        rootLayer.addSublayer(laptopBaseLayer)
        rootLayer.addSublayer(leftPawBlur)
        rootLayer.addSublayer(rightPawBlur)
        rootLayer.addSublayer(leftPawLayer)
        rootLayer.addSublayer(rightPawLayer)

        characterContainer.addSublayer(sweatLayer)
        amberDotLayer.opacity = 0
        rootLayer.addSublayer(amberDotLayer)

        for (i, z) in zLayers.enumerated() {
            z.string = i == 1 ? "Z" : "z"
            z.alignmentMode = .center
            z.opacity = 0
            rootLayer.addSublayer(z)
        }

        for spark in sparkLayers {
            spark.opacity = 0
            rootLayer.addSublayer(spark)
        }

        updateContentsScale(scale, on: rootLayer)
    }

    private func updateVectorVsFrameVisibility() {
        let isFramePack: Bool
        if case .custom(let pack) = selection, pack.manifest.kind == .frames {
            isFramePack = true
        } else {
            isFramePack = false
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        customFrameLayer.isHidden = !isFramePack
        let vectorLayers: [CALayer] = [
            tuftLayer, bodyLayer, blushLeftLayer, blushRightLayer, mouthLayer,
            leftEyeContainer, rightEyeContainer, leftClosedEye, rightClosedEye,
            leftHappyEye, rightHappyEye, leftPawLayer, rightPawLayer,
            leftPawBlur, rightPawBlur, sweatLayer
        ]
        for l in vectorLayers {
            l.isHidden = isFramePack
        }
        CATransaction.commit()
    }

    private func updateContentsScale(_ scale: CGFloat, on layer: CALayer) {
        layer.contentsScale = scale
        layer.sublayers?.forEach { updateContentsScale(scale, on: $0) }
    }

    private var activeShapeVariant: BuiltInSpriteID {
        switch selection {
        case .builtIn(let id):
            return id
        case .custom(let pack):
            switch pack.manifest.vector?.bodyShape {
            case "pebble": return .pebble
            case "dew": return .dew
            default: return .sprout
            }
        }
    }

    private func layoutGeometry() {
        let w = canvasSize.width
        let h = canvasSize.height
        let unit = min(w / 34.0, h / 22.0)
        let cx = w * 0.5
        let baseY = h * 0.14

        characterContainer.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        characterContainer.anchorPoint = CGPoint(x: 0.5, y: 0.18)
        characterContainer.position = CGPoint(x: cx, y: h * 0.18)

        customFrameLayer.frame = CGRect(x: w * 0.08, y: h * 0.06, width: w * 0.84, height: h * 0.88)

        let shape = activeShapeVariant
        let bodyW: CGFloat
        let bodyH: CGFloat
        switch shape {
        case .sprout:
            bodyW = 20.0 * unit
            bodyH = 14.5 * unit
        case .pebble:
            bodyW = 22.0 * unit
            bodyH = 12.6 * unit
        case .dew:
            bodyW = 18.2 * unit
            bodyH = 15.6 * unit
        }

        let bx = cx - bodyW * 0.5
        let by = baseY
        let bodyPath = CGMutablePath()

        switch shape {
        case .sprout:
            bodyPath.move(to: CGPoint(x: bx + bodyW * 0.5, y: by + bodyH))
            bodyPath.addCurve(
                to: CGPoint(x: bx + bodyW, y: by + bodyH * 0.34),
                control1: CGPoint(x: bx + bodyW * 0.88, y: by + bodyH),
                control2: CGPoint(x: bx + bodyW, y: by + bodyH * 0.68)
            )
            bodyPath.addCurve(
                to: CGPoint(x: bx + bodyW * 0.5, y: by),
                control1: CGPoint(x: bx + bodyW, y: by + bodyH * 0.06),
                control2: CGPoint(x: bx + bodyW * 0.78, y: by)
            )
            bodyPath.addCurve(
                to: CGPoint(x: bx, y: by + bodyH * 0.34),
                control1: CGPoint(x: bx + bodyW * 0.22, y: by),
                control2: CGPoint(x: bx, y: by + bodyH * 0.06)
            )
            bodyPath.addCurve(
                to: CGPoint(x: bx + bodyW * 0.5, y: by + bodyH),
                control1: CGPoint(x: bx, y: by + bodyH * 0.68),
                control2: CGPoint(x: bx + bodyW * 0.12, y: by + bodyH)
            )
            bodyPath.closeSubpath()

        case .pebble:
            // Wide cozy river-stone / cloud-puff curve
            bodyPath.addRoundedRect(in: CGRect(x: bx, y: by, width: bodyW, height: bodyH), cornerWidth: bodyW * 0.44, cornerHeight: bodyH * 0.48)

        case .dew:
            // Tall pear/dewdrop bun
            bodyPath.move(to: CGPoint(x: cx, y: by + bodyH))
            bodyPath.addCurve(
                to: CGPoint(x: bx + bodyW, y: by + bodyH * 0.28),
                control1: CGPoint(x: cx + bodyW * 0.38, y: by + bodyH),
                control2: CGPoint(x: bx + bodyW, y: by + bodyH * 0.62)
            )
            bodyPath.addCurve(
                to: CGPoint(x: cx, y: by),
                control1: CGPoint(x: bx + bodyW, y: by + bodyH * 0.04),
                control2: CGPoint(x: cx + bodyW * 0.25, y: by)
            )
            bodyPath.addCurve(
                to: CGPoint(x: bx, y: by + bodyH * 0.28),
                control1: CGPoint(x: cx - bodyW * 0.25, y: by),
                control2: CGPoint(x: bx, y: by + bodyH * 0.04)
            )
            bodyPath.addCurve(
                to: CGPoint(x: cx, y: by + bodyH),
                control1: CGPoint(x: bx, y: by + bodyH * 0.62),
                control2: CGPoint(x: cx - bodyW * 0.38, y: by + bodyH)
            )
            bodyPath.closeSubpath()
        }
        bodyLayer.path = bodyPath
        bodyLayer.lineWidth = max(1.1, 1.25 * unit)

        // Crown / Tuft per sprite variant
        let tuftW = 8.0 * unit
        let tuftH = 6.2 * unit
        tuftLayer.bounds = CGRect(x: 0, y: 0, width: tuftW, height: tuftH)
        tuftLayer.anchorPoint = CGPoint(x: 0.45, y: 0.05)
        tuftLayer.position = CGPoint(x: cx, y: by + bodyH - 0.8 * unit)

        switch shape {
        case .sprout:
            let leafPath = CGMutablePath()
            leafPath.move(to: CGPoint(x: tuftW * 0.45, y: 0))
            leafPath.addQuadCurve(to: CGPoint(x: tuftW * 0.94, y: tuftH * 0.92), control: CGPoint(x: tuftW * 0.16, y: tuftH * 0.82))
            leafPath.addQuadCurve(to: CGPoint(x: tuftW * 0.45, y: 0), control: CGPoint(x: tuftW * 0.98, y: tuftH * 0.22))
            tuftLayer.path = leafPath

            let veinPath = CGMutablePath()
            veinPath.move(to: CGPoint(x: tuftW * 0.46, y: tuftH * 0.1))
            veinPath.addQuadCurve(to: CGPoint(x: tuftW * 0.80, y: tuftH * 0.72), control: CGPoint(x: tuftW * 0.56, y: tuftH * 0.48))
            tuftVeinLayer.path = veinPath
            tuftVeinLayer.isHidden = false

        case .pebble:
            // Curled fern sprout
            let fern = CGMutablePath()
            fern.move(to: CGPoint(x: tuftW * 0.45, y: 0))
            fern.addCurve(
                to: CGPoint(x: tuftW * 0.78, y: tuftH * 0.72),
                control1: CGPoint(x: tuftW * 0.38, y: tuftH * 0.85),
                control2: CGPoint(x: tuftW * 0.95, y: tuftH * 0.98)
            )
            fern.addEllipse(in: CGRect(x: tuftW * 0.62, y: tuftH * 0.56, width: 2.2 * unit, height: 2.2 * unit))
            tuftLayer.path = fern
            tuftVeinLayer.isHidden = true

        case .dew:
            // Twin round antennae buds
            let buds = CGMutablePath()
            buds.move(to: CGPoint(x: tuftW * 0.34, y: 0))
            buds.addLine(to: CGPoint(x: tuftW * 0.18, y: tuftH * 0.72))
            buds.addEllipse(in: CGRect(x: tuftW * 0.04, y: tuftH * 0.56, width: 2.4 * unit, height: 2.4 * unit))
            buds.move(to: CGPoint(x: tuftW * 0.56, y: 0))
            buds.addLine(to: CGPoint(x: tuftW * 0.74, y: tuftH * 0.72))
            buds.addEllipse(in: CGRect(x: tuftW * 0.60, y: tuftH * 0.56, width: 2.4 * unit, height: 2.4 * unit))
            tuftLayer.path = buds
            tuftVeinLayer.isHidden = true
        }

        tuftVeinLayer.fillColor = nil
        tuftVeinLayer.lineWidth = max(0.7, 0.7 * unit)
        tuftVeinLayer.lineCap = .round

        // Eyes
        let eyeW = (shape == .pebble ? 3.2 : 3.5) * unit
        let eyeH = (shape == .pebble ? 3.5 : 4.2) * unit
        let eyeY = by + bodyH * 0.49
        let eyeSpacing = (shape == .pebble ? 4.8 : (shape == .dew ? 3.7 : 4.1)) * unit

        leftEyeContainer.bounds = CGRect(x: 0, y: 0, width: eyeW, height: eyeH)
        leftEyeContainer.position = CGPoint(x: cx - eyeSpacing, y: eyeY)
        rightEyeContainer.bounds = CGRect(x: 0, y: 0, width: eyeW, height: eyeH)
        rightEyeContainer.position = CGPoint(x: cx + eyeSpacing, y: eyeY)

        let scleraPath = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: eyeW, height: eyeH), transform: nil)
        leftEyeSclera.path = scleraPath
        rightEyeSclera.path = scleraPath

        let pupilW = eyeW * 0.52
        let pupilH = eyeH * 0.56
        let pupilRect = CGRect(x: (eyeW - pupilW) * 0.5, y: (eyeH - pupilH) * 0.46, width: pupilW, height: pupilH)
        let pupilPath = CGPath(ellipseIn: pupilRect, transform: nil)
        leftPupil.path = pupilPath
        rightPupil.path = pupilPath

        let closedPathL = CGMutablePath()
        closedPathL.move(to: CGPoint(x: cx - eyeSpacing - 1.6 * unit, y: eyeY))
        closedPathL.addQuadCurve(to: CGPoint(x: cx - eyeSpacing + 1.6 * unit, y: eyeY), control: CGPoint(x: cx - eyeSpacing, y: eyeY - 1.3 * unit))
        leftClosedEye.path = closedPathL
        leftClosedEye.fillColor = nil
        leftClosedEye.lineWidth = max(1.1, 1.15 * unit)
        leftClosedEye.lineCap = .round

        let closedPathR = CGMutablePath()
        closedPathR.move(to: CGPoint(x: cx + eyeSpacing - 1.6 * unit, y: eyeY))
        closedPathR.addQuadCurve(to: CGPoint(x: cx + eyeSpacing + 1.6 * unit, y: eyeY), control: CGPoint(x: cx + eyeSpacing, y: eyeY - 1.3 * unit))
        rightClosedEye.path = closedPathR
        rightClosedEye.fillColor = nil
        rightClosedEye.lineWidth = max(1.1, 1.15 * unit)
        rightClosedEye.lineCap = .round

        let happyPathL = CGMutablePath()
        happyPathL.move(to: CGPoint(x: cx - eyeSpacing - 1.7 * unit, y: eyeY - 0.5 * unit))
        happyPathL.addQuadCurve(to: CGPoint(x: cx - eyeSpacing + 1.7 * unit, y: eyeY - 0.5 * unit), control: CGPoint(x: cx - eyeSpacing, y: eyeY + 1.9 * unit))
        leftHappyEye.path = happyPathL
        leftHappyEye.fillColor = nil
        leftHappyEye.lineWidth = max(1.2, 1.25 * unit)
        leftHappyEye.lineCap = .round

        let happyPathR = CGMutablePath()
        happyPathR.move(to: CGPoint(x: cx + eyeSpacing - 1.7 * unit, y: eyeY - 0.5 * unit))
        happyPathR.addQuadCurve(to: CGPoint(x: cx + eyeSpacing + 1.7 * unit, y: eyeY - 0.5 * unit), control: CGPoint(x: cx + eyeSpacing, y: eyeY + 1.9 * unit))
        rightHappyEye.path = happyPathR
        rightHappyEye.fillColor = nil
        rightHappyEye.lineWidth = max(1.2, 1.25 * unit)
        rightHappyEye.lineCap = .round

        blushLeftLayer.path = CGPath(ellipseIn: CGRect(x: cx - eyeSpacing - 2.9 * unit, y: eyeY - 3.3 * unit, width: 2.6 * unit, height: 1.5 * unit), transform: nil)
        blushRightLayer.path = CGPath(ellipseIn: CGRect(x: cx + eyeSpacing + 0.3 * unit, y: eyeY - 3.3 * unit, width: 2.6 * unit, height: 1.5 * unit), transform: nil)

        let mouthR = 1.6 * unit
        mouthLayer.bounds = CGRect(x: 0, y: 0, width: mouthR * 2, height: mouthR * 2.2)
        mouthLayer.position = CGPoint(x: cx, y: by + bodyH * 0.27)
        mouthLayer.path = CGPath(ellipseIn: mouthLayer.bounds, transform: nil)

        let pawW = 5.0 * unit
        let pawH = 3.8 * unit
        let pawY = by + 2.2 * unit
        let pawOffsetX = bodyW * 0.52

        leftPawLayer.bounds = CGRect(x: 0, y: 0, width: pawW, height: pawH)
        leftPawLayer.position = CGPoint(x: cx - pawOffsetX, y: pawY)
        leftPawLayer.path = CGPath(roundedRect: leftPawLayer.bounds, cornerWidth: pawW * 0.48, cornerHeight: pawH * 0.48, transform: nil)
        leftPawLayer.lineWidth = max(0.9, 1.0 * unit)

        rightPawLayer.bounds = CGRect(x: 0, y: 0, width: pawW, height: pawH)
        rightPawLayer.position = CGPoint(x: cx + pawOffsetX, y: pawY)
        rightPawLayer.path = CGPath(roundedRect: rightPawLayer.bounds, cornerWidth: pawW * 0.48, cornerHeight: pawH * 0.48, transform: nil)
        rightPawLayer.lineWidth = max(0.9, 1.0 * unit)

        let blurArcL = CGMutablePath()
        blurArcL.move(to: CGPoint(x: cx - pawOffsetX - 2.2 * unit, y: pawY + 3.2 * unit))
        blurArcL.addQuadCurve(to: CGPoint(x: cx - pawOffsetX + 2.2 * unit, y: pawY + 3.2 * unit), control: CGPoint(x: cx - pawOffsetX, y: pawY + 5.6 * unit))
        leftPawBlur.path = blurArcL
        leftPawBlur.fillColor = nil
        leftPawBlur.lineWidth = max(1.0, 1.1 * unit)
        leftPawBlur.lineCap = .round

        let blurArcR = CGMutablePath()
        blurArcR.move(to: CGPoint(x: cx + pawOffsetX - 2.2 * unit, y: pawY + 3.2 * unit))
        blurArcR.addQuadCurve(to: CGPoint(x: cx + pawOffsetX + 2.2 * unit, y: pawY + 3.2 * unit), control: CGPoint(x: cx + pawOffsetX, y: pawY + 5.6 * unit))
        rightPawBlur.path = blurArcR
        rightPawBlur.fillColor = nil
        rightPawBlur.lineWidth = max(1.0, 1.1 * unit)
        rightPawBlur.lineCap = .round

        let swW = 2.6 * unit
        let swH = 3.8 * unit
        sweatLayer.bounds = CGRect(x: 0, y: 0, width: swW, height: swH)
        sweatLayer.position = CGPoint(x: cx + bodyW * 0.44, y: by + bodyH * 0.84)
        let swPath = CGMutablePath()
        swPath.move(to: CGPoint(x: swW * 0.5, y: swH))
        swPath.addQuadCurve(to: CGPoint(x: swW, y: swH * 0.35), control: CGPoint(x: swW, y: swH * 0.65))
        swPath.addArc(center: CGPoint(x: swW * 0.5, y: swH * 0.35), radius: swW * 0.5, startAngle: 0, endAngle: .pi, clockwise: true)
        swPath.addQuadCurve(to: CGPoint(x: swW * 0.5, y: swH), control: CGPoint(x: 0, y: swH * 0.65))
        sweatLayer.path = swPath

        for (i, z) in zLayers.enumerated() {
            let fontSize = (4.8 + Double(i) * 1.1) * unit
            z.font = NSFont.systemFont(ofSize: fontSize, weight: .bold)
            z.fontSize = fontSize
            z.bounds = CGRect(x: 0, y: 0, width: 9 * unit, height: 9 * unit)
            z.position = CGPoint(x: cx + bodyW * 0.52 + CGFloat(i) * 1.4 * unit, y: by + bodyH * 0.65)
        }

        let sparkSize = 2.4 * unit
        let spPath = CGMutablePath()
        spPath.move(to: CGPoint(x: sparkSize * 0.5, y: 0))
        spPath.addLine(to: CGPoint(x: sparkSize, y: sparkSize * 0.5))
        spPath.addLine(to: CGPoint(x: sparkSize * 0.5, y: sparkSize))
        spPath.addLine(to: CGPoint(x: 0, y: sparkSize * 0.5))
        spPath.closeSubpath()
        for (i, spark) in sparkLayers.enumerated() {
            spark.bounds = CGRect(x: 0, y: 0, width: sparkSize, height: sparkSize)
            spark.path = spPath
            let angle = Double(i) * (.pi * 0.5) + 0.5
            let rx = cos(angle) * 11.5 * unit
            let ry = sin(angle) * 7.5 * unit
            spark.position = CGPoint(x: cx + rx, y: by + bodyH * 0.65 + ry)
        }

        // Tiny laptop perched in front of paws
        let lapW = 10.5 * unit
        let lapH = 1.6 * unit
        laptopBaseLayer.bounds = CGRect(x: 0, y: 0, width: lapW, height: lapH)
        laptopBaseLayer.position = CGPoint(x: cx, y: by + 0.9 * unit)
        laptopBaseLayer.path = CGPath(roundedRect: laptopBaseLayer.bounds, cornerWidth: 0.6 * unit, cornerHeight: 0.6 * unit, transform: nil)
        laptopBaseLayer.lineWidth = max(0.7, 0.8 * unit)
        laptopBaseLayer.opacity = 0

        let scrW = 9.0 * unit
        let scrH = 5.4 * unit
        laptopScreenLayer.bounds = CGRect(x: 0, y: 0, width: scrW, height: scrH)
        laptopScreenLayer.anchorPoint = CGPoint(x: 0.5, y: 0.0)
        laptopScreenLayer.position = CGPoint(x: cx, y: by + 1.5 * unit)
        laptopScreenLayer.path = CGPath(roundedRect: laptopScreenLayer.bounds, cornerWidth: 0.9 * unit, cornerHeight: 0.9 * unit, transform: nil)
        laptopScreenLayer.lineWidth = max(0.8, 0.85 * unit)
        laptopScreenLayer.opacity = 0

        // Amber "needs you" dot at top-right
        let dotR = 4.6 * unit
        amberDotLayer.bounds = CGRect(x: 0, y: 0, width: dotR, height: dotR)
        amberDotLayer.position = CGPoint(x: w - 4.2 * unit, y: h - 4.2 * unit)
        amberDotLayer.path = CGPath(ellipseIn: amberDotLayer.bounds, transform: nil)
        amberDotLayer.lineWidth = max(0.9, 1.0 * unit)
    }

    private func applyColors(isDark: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        switch style {
        case .menuBarAdaptive:
            let ink = isDark ? NSColor.white.cgColor : NSColor.black.withAlphaComponent(0.88).cgColor
            let inverse = isDark ? NSColor.black.withAlphaComponent(0.9).cgColor : NSColor.white.cgColor
            let halo = isDark ? NSColor.black.withAlphaComponent(0.35).cgColor : NSColor.white.withAlphaComponent(0.45).cgColor

            bodyLayer.fillColor = ink
            bodyLayer.strokeColor = halo
            tuftLayer.fillColor = ink
            tuftLayer.strokeColor = halo
            tuftLayer.lineWidth = max(0.8, bodyLayer.lineWidth * 0.65)
            tuftVeinLayer.strokeColor = inverse

            leftEyeSclera.fillColor = inverse
            rightEyeSclera.fillColor = inverse
            leftPupil.fillColor = ink
            rightPupil.fillColor = ink

            leftClosedEye.strokeColor = inverse
            rightClosedEye.strokeColor = inverse
            leftHappyEye.strokeColor = inverse
            rightHappyEye.strokeColor = inverse
            mouthLayer.fillColor = inverse

            blushLeftLayer.fillColor = NSColor.systemPink.withAlphaComponent(0.75).cgColor
            blushRightLayer.fillColor = NSColor.systemPink.withAlphaComponent(0.75).cgColor

            leftPawLayer.fillColor = ink
            leftPawLayer.strokeColor = halo
            rightPawLayer.fillColor = ink
            rightPawLayer.strokeColor = halo
            leftPawBlur.strokeColor = ink
            rightPawBlur.strokeColor = ink

            sweatLayer.fillColor = NSColor.systemCyan.cgColor
            laptopBaseLayer.fillColor = ink
            laptopBaseLayer.strokeColor = halo
            laptopScreenLayer.fillColor = NSColor.systemTeal.withAlphaComponent(0.9).cgColor
            laptopScreenLayer.strokeColor = ink
            amberDotLayer.fillColor = NSColor.systemOrange.cgColor
            amberDotLayer.strokeColor = halo
            for z in zLayers { z.foregroundColor = ink }
            for s in sparkLayers { s.fillColor = NSColor.systemYellow.cgColor }

        case .fullColor:
            let palette = resolveFullColorPalette()
            bodyLayer.fillColor = palette.body
            bodyLayer.strokeColor = palette.outline
            tuftLayer.fillColor = palette.tuft
            tuftLayer.strokeColor = palette.outline
            tuftLayer.lineWidth = max(1.0, bodyLayer.lineWidth * 0.75)
            tuftVeinLayer.strokeColor = palette.outline.copy(alpha: 0.55)

            leftEyeSclera.fillColor = palette.outline
            rightEyeSclera.fillColor = palette.outline
            leftPupil.fillColor = NSColor.white.cgColor
            rightPupil.fillColor = NSColor.white.cgColor

            leftClosedEye.strokeColor = palette.outline
            rightClosedEye.strokeColor = palette.outline
            leftHappyEye.strokeColor = palette.outline
            rightHappyEye.strokeColor = palette.outline
            mouthLayer.fillColor = NSColor(srgbRed: 0.88, green: 0.42, blue: 0.45, alpha: 1.0).cgColor

            blushLeftLayer.fillColor = palette.blush.copy(alpha: 0.65)
            blushRightLayer.fillColor = palette.blush.copy(alpha: 0.65)

            leftPawLayer.fillColor = palette.paw
            leftPawLayer.strokeColor = palette.outline
            rightPawLayer.fillColor = palette.paw
            rightPawLayer.strokeColor = palette.outline
            leftPawBlur.strokeColor = palette.outline.copy(alpha: 0.45)
            rightPawBlur.strokeColor = palette.outline.copy(alpha: 0.45)

            sweatLayer.fillColor = NSColor.systemTeal.cgColor
            laptopBaseLayer.fillColor = NSColor(srgbRed: 0.78, green: 0.81, blue: 0.86, alpha: 1.0).cgColor
            laptopBaseLayer.strokeColor = palette.outline
            laptopScreenLayer.fillColor = NSColor(srgbRed: 0.25, green: 0.72, blue: 0.96, alpha: 1.0).cgColor
            laptopScreenLayer.strokeColor = palette.outline
            amberDotLayer.fillColor = NSColor(srgbRed: 0.96, green: 0.62, blue: 0.04, alpha: 1.0).cgColor
            amberDotLayer.strokeColor = NSColor.white.cgColor
            for z in zLayers { z.foregroundColor = isDark ? NSColor.white.withAlphaComponent(0.85).cgColor : palette.outline }
            for s in sparkLayers { s.fillColor = NSColor.systemYellow.cgColor }
        }

        CATransaction.commit()
    }

    private func resolveFullColorPalette() -> (body: CGColor, paw: CGColor, outline: CGColor, tuft: CGColor, blush: CGColor) {
        switch selection {
        case .builtIn(.sprout):
            return (
                NSColor(srgbRed: 0.96, green: 0.98, blue: 0.93, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.91, green: 0.95, blue: 0.87, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.14, green: 0.18, blue: 0.16, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.25, green: 0.78, blue: 0.44, alpha: 1.0).cgColor,
                NSColor(srgbRed: 1.0, green: 0.58, blue: 0.62, alpha: 1.0).cgColor
            )
        case .builtIn(.pebble):
            return (
                NSColor(srgbRed: 0.93, green: 0.94, blue: 0.98, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.86, green: 0.88, blue: 0.95, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.18, green: 0.20, blue: 0.30, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.45, green: 0.54, blue: 0.94, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.96, green: 0.60, blue: 0.76, alpha: 1.0).cgColor
            )
        case .builtIn(.dew):
            return (
                NSColor(srgbRed: 1.0, green: 0.95, blue: 0.92, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.98, green: 0.88, blue: 0.83, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.24, green: 0.16, blue: 0.16, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.97, green: 0.52, blue: 0.42, alpha: 1.0).cgColor,
                NSColor(srgbRed: 1.0, green: 0.52, blue: 0.52, alpha: 1.0).cgColor
            )
        case .custom(let pack):
            if let vec = pack.manifest.vector {
                let body = Self.cgColor(fromHex: vec.bodyHex) ?? NSColor.white.cgColor
                let outline = Self.cgColor(fromHex: vec.outlineHex) ?? NSColor.black.cgColor
                let tuft = Self.cgColor(fromHex: vec.tuftHex) ?? NSColor.systemGreen.cgColor
                let blush = Self.cgColor(fromHex: vec.blushHex) ?? NSColor.systemPink.cgColor
                return (body, body, outline, tuft, blush)
            }
            return (
                NSColor.white.cgColor, NSColor.white.cgColor,
                NSColor.black.cgColor, NSColor.systemGreen.cgColor, NSColor.systemPink.cgColor
            )
        }
    }

    private static func cgColor(fromHex hex: String) -> CGColor? {
        guard hex.hasPrefix("#"), hex.count == 7,
              let val = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        let r = CGFloat((val >> 16) & 0xFF) / 255.0
        let g = CGFloat((val >> 8) & 0xFF) / 255.0
        let b = CGFloat(val & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0).cgColor
    }

    private func updateSleepZs(opacity: Float, phase: Double, unit: CGFloat) {
        guard opacity > 0.02 else {
            for z in zLayers { z.opacity = 0 }
            return
        }
        for (i, z) in zLayers.enumerated() {
            let cycle = ((phase * 0.35) + Double(i) * 0.33).truncatingRemainder(dividingBy: 1.0)
            let fade = sin(cycle * .pi)
            z.opacity = opacity * Float(max(0, fade))
            let driftY = CGFloat(cycle * 7.5) * unit
            let swayX = CGFloat(sin(cycle * .pi * 2.0) * 1.2) * unit
            z.transform = CATransform3DMakeTranslation(swayX, driftY, 0)
        }
    }

    private func updateSparks(strength: Float, phase: Double, unit: CGFloat, isCelebration: Bool) {
        guard strength > 0.02 else {
            for s in sparkLayers { s.opacity = 0 }
            return
        }
        for (i, s) in sparkLayers.enumerated() {
            let speed = isCelebration ? 2.2 : 4.2
            let cycle = ((phase * speed) + Double(i) * 0.25).truncatingRemainder(dividingBy: 1.0)
            let pulse = sin(cycle * .pi)
            s.opacity = strength * Float(max(0, pulse))
            let scale = CGFloat(0.5 + 0.75 * pulse)
            let lift = CGFloat(cycle * 3.0) * unit
            var t = CATransform3DMakeTranslation(0, lift, 0)
            t = CATransform3DScale(t, scale, scale, 1)
            s.transform = t
        }
    }
}

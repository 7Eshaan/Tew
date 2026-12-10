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

    private var selection: SpriteSelection = .builtIn(.cat)
    private var loadedFrames: [String: CGImage] = [:]

    // Scene hierarchy
    private let characterContainer = CALayer()
    private let customFrameLayer = CALayer()

    private let bodyLayer = CAShapeLayer() // torso (mostly behind the desk strip)
    private let headLayer = CAShapeLayer() // big bongo-style head
    private let deskLayer = CAShapeLayer() // surface the paws hammer
    private let smileLayer = CAShapeLayer()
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

    // Animal identity layers (ears / tail / nose / markings)
    private let leftEarLayer = CAShapeLayer()
    private let rightEarLayer = CAShapeLayer()
    private let leftInnerEarLayer = CAShapeLayer()
    private let rightInnerEarLayer = CAShapeLayer()
    private let tailLayer = CAShapeLayer()
    private let noseLayer = CAShapeLayer()
    private let markingLayer = CAShapeLayer()
    private let whiskerLayer = CAShapeLayer()
    private var leftEarBaseAngle: CGFloat = 0
    private var rightEarBaseAngle: CGFloat = 0

    private let leftPawLayer = CAShapeLayer()
    private let rightPawLayer = CAShapeLayer()
    private let leftToeLayer = CAShapeLayer()
    private let rightToeLayer = CAShapeLayer()
    private let leftPupilHighlight = CALayer()
    private let rightPupilHighlight = CALayer()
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

        // Ears follow the tuft spring with ~1/3 amplitude (secondary lag, never hard-cut)
        let earLag = CGFloat(snapshot.tuftAngle) * 0.35
        leftEarLayer.transform = CATransform3DMakeRotation(leftEarBaseAngle + earLag, 0, 0, 1)
        rightEarLayer.transform = CATransform3DMakeRotation(rightEarBaseAngle + earLag, 0, 0, 1)
        leftInnerEarLayer.transform = leftEarLayer.transform
        rightInnerEarLayer.transform = rightEarLayer.transform

        // Tail wag scales with typing intensity; gentle sway when idle in agent states
        let wag = CGFloat(sin(snapshot.sparkPhase * 9.0)) * (0.05 + CGFloat(snapshot.intensity) * 0.20)
            + CGFloat(snapshot.tuftAngle) * 0.30
        tailLayer.transform = CATransform3DMakeRotation(wag, 0, 0, 1)

        // Bongo paw strikes: paws REST on the desk; a tap lifts the paw and
        // the spring decay slaps it back down (press=1 at the hit instant).
        let pawRaise = 1.6 * unit
        let leftPawY = max(-0.5 * unit, CGFloat(snapshot.leftPawPress) * pawRaise)
        leftPawLayer.transform = CATransform3DMakeTranslation(0, leftPawY, 0)
        if snapshot.agentWaveAmount > 0.1 {
            let waveAngle = CGFloat(sin(snapshot.sparkPhase * 9.0) * 0.45 * snapshot.agentWaveAmount)
            let liftUp = 2.0 * unit + CGFloat(snapshot.agentWaveAmount) * 4.2 * unit
            var wt = CATransform3DMakeTranslation(CGFloat(snapshot.agentWaveAmount) * 1.2 * unit, liftUp, 0)
            wt = CATransform3DRotate(wt, waveAngle, 0, 0, 1)
            rightPawLayer.transform = wt
        } else {
            let rightPawY = max(-0.5 * unit, CGFloat(snapshot.rightPawPress) * pawRaise)
            rightPawLayer.transform = CATransform3DMakeTranslation(0, rightPawY, 0)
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

        // Resting smile fades out as the yawn/pant mouth opens; widens when happy
        smileLayer.opacity = Float(max(0.0, 1.0 - mouthOpen)) * (1.0 - Float(sleepFactor))
        let smileScale = CGFloat(1.0 + happyFactor * 0.30)
        smileLayer.transform = CATransform3DMakeScale(smileScale, smileScale, 1)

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

        // Bongo pose: tail behind torso, big head in front, ears over the head
        characterContainer.addSublayer(tailLayer)
        characterContainer.addSublayer(bodyLayer)
        characterContainer.addSublayer(headLayer)
        characterContainer.addSublayer(leftEarLayer)
        characterContainer.addSublayer(rightEarLayer)
        characterContainer.addSublayer(leftInnerEarLayer)
        characterContainer.addSublayer(rightInnerEarLayer)
        characterContainer.addSublayer(tuftLayer)
        tuftLayer.addSublayer(tuftVeinLayer)

        characterContainer.addSublayer(markingLayer)
        characterContainer.addSublayer(noseLayer)
        characterContainer.addSublayer(whiskerLayer)
        characterContainer.addSublayer(blushLeftLayer)
        characterContainer.addSublayer(blushRightLayer)
        characterContainer.addSublayer(smileLayer)
        characterContainer.addSublayer(mouthLayer)

        characterContainer.addSublayer(leftEyeContainer)
        characterContainer.addSublayer(rightEyeContainer)
        leftEyeContainer.addSublayer(leftEyeSclera)
        leftEyeContainer.addSublayer(leftPupil)
        rightEyeContainer.addSublayer(rightEyeSclera)
        rightEyeContainer.addSublayer(rightPupil)
        leftPupil.addSublayer(leftPupilHighlight)
        rightPupil.addSublayer(rightPupilHighlight)

        characterContainer.addSublayer(leftClosedEye)
        characterContainer.addSublayer(rightClosedEye)
        characterContainer.addSublayer(leftHappyEye)
        characterContainer.addSublayer(rightHappyEye)

        // Desk strip sits in front of the torso but behind the hammering paws
        rootLayer.addSublayer(deskLayer)
        rootLayer.addSublayer(laptopScreenLayer)
        rootLayer.addSublayer(laptopBaseLayer)
        rootLayer.addSublayer(leftPawBlur)
        rootLayer.addSublayer(rightPawBlur)
        rootLayer.addSublayer(leftPawLayer)
        rootLayer.addSublayer(rightPawLayer)
        leftPawLayer.addSublayer(leftToeLayer)
        rightPawLayer.addSublayer(rightToeLayer)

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
            tuftLayer, bodyLayer, headLayer, deskLayer, smileLayer,
            blushLeftLayer, blushRightLayer, mouthLayer,
            leftEyeContainer, rightEyeContainer, leftClosedEye, rightClosedEye,
            leftHappyEye, rightHappyEye, leftPawLayer, rightPawLayer,
            leftPawBlur, rightPawBlur, sweatLayer,
            leftEarLayer, rightEarLayer, leftInnerEarLayer, rightInnerEarLayer,
            tailLayer, noseLayer, markingLayer, whiskerLayer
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
            case "dog", "pebble": return .dog
            case "bunny", "dew": return .bunny
            default: return .cat // "cat", legacy "drop", unknown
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
        // Bongo proportions: BIG head (bodyW/bodyH below are HEAD dims,
        // `by` is the head's bottom edge), small torso peeking behind the desk.
        let bodyW: CGFloat
        let bodyH: CGFloat
        switch shape {
        case .cat:
            bodyW = 21.0 * unit
            bodyH = 11.8 * unit
        case .dog:
            bodyW = 22.0 * unit
            bodyH = 12.6 * unit
        case .bunny:
            bodyW = 19.5 * unit
            bodyH = 11.2 * unit
        }

        let bx = cx - bodyW * 0.5
        let by = baseY + 1.7 * unit // head bottom edge
        let bodyPath = CGMutablePath()

        switch shape {
        case .cat:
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

        case .dog:
            // Wide cozy puppy-cheek loaf
            bodyPath.addRoundedRect(in: CGRect(x: bx, y: by, width: bodyW, height: bodyH), cornerWidth: bodyW * 0.44, cornerHeight: bodyH * 0.48)

        case .bunny:
            // Tall pear-shaped bunny body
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
        // Head path (bodyPath built above from head dims)
        headLayer.path = bodyPath
        headLayer.lineWidth = max(1.0, 1.1 * unit)

        // Torso: small rounded shape from below the desk up behind the head
        let torsoW = bodyW * 0.55
        let torsoBottom = baseY - 0.6 * unit
        let torsoTop = by + 3.5 * unit
        let torsoPath = CGMutablePath()
        torsoPath.addRoundedRect(
            in: CGRect(x: cx - torsoW * 0.5, y: torsoBottom, width: torsoW, height: torsoTop - torsoBottom),
            cornerWidth: torsoW * 0.32, cornerHeight: 2.2 * unit
        )
        bodyLayer.path = torsoPath
        bodyLayer.lineWidth = max(1.0, 1.1 * unit)

        // Crown / Tuft per sprite variant
        let tuftW = 8.0 * unit
        let tuftH = 6.2 * unit
        tuftLayer.bounds = CGRect(x: 0, y: 0, width: tuftW, height: tuftH)
        tuftLayer.anchorPoint = CGPoint(x: 0.45, y: 0.05)
        tuftLayer.position = CGPoint(x: cx, y: by + bodyH - 0.8 * unit)

        // Forehead tuft per animal (the spring-lag piece)
        tuftLayer.lineJoin = .round
        switch shape {
        case .cat:
            // Three little rounded spikes between the ears
            let spikes = CGMutablePath()
            spikes.move(to: CGPoint(x: tuftW * 0.18, y: 0))
            spikes.addLine(to: CGPoint(x: tuftW * 0.28, y: tuftH * 0.72))
            spikes.addLine(to: CGPoint(x: tuftW * 0.44, y: 0))
            spikes.addLine(to: CGPoint(x: tuftW * 0.54, y: tuftH * 0.92))
            spikes.addLine(to: CGPoint(x: tuftW * 0.64, y: 0))
            spikes.addLine(to: CGPoint(x: tuftW * 0.74, y: tuftH * 0.66))
            spikes.addLine(to: CGPoint(x: tuftW * 0.84, y: 0))
            spikes.closeSubpath()
            tuftLayer.path = spikes
            tuftVeinLayer.isHidden = true

        case .dog:
            // Little curl of fur on top of the head
            let curl = CGMutablePath()
            curl.move(to: CGPoint(x: tuftW * 0.38, y: 0))
            curl.addCurve(
                to: CGPoint(x: tuftW * 0.72, y: tuftH * 0.58),
                control1: CGPoint(x: tuftW * 0.34, y: tuftH * 0.78),
                control2: CGPoint(x: tuftW * 0.88, y: tuftH * 0.86)
            )
            curl.addCurve(
                to: CGPoint(x: tuftW * 0.52, y: tuftH * 0.34),
                control1: CGPoint(x: tuftW * 0.80, y: tuftH * 0.40),
                control2: CGPoint(x: tuftW * 0.64, y: tuftH * 0.30)
            )
            curl.closeSubpath()
            tuftLayer.path = curl
            tuftVeinLayer.isHidden = true

        case .bunny:
            // Soft puff of fur between the long ears
            let puff = CGMutablePath()
            puff.addEllipse(in: CGRect(x: tuftW * 0.22, y: 0, width: 3.6 * unit, height: 3.0 * unit))
            puff.addEllipse(in: CGRect(x: tuftW * 0.42, y: tuftH * 0.18, width: 3.4 * unit, height: 3.2 * unit))
            tuftLayer.path = puff
            tuftVeinLayer.isHidden = true
        }

        tuftVeinLayer.fillColor = nil
        tuftVeinLayer.lineWidth = max(0.7, 0.7 * unit)
        tuftVeinLayer.lineCap = .round

        // MARK: - Animal ears, tail, nose, markings
        let headTopY = by + bodyH
        switch shape {
        case .cat:
            // Pointy triangular ears, tips leaning outward
            let earW = 7.5 * unit, earH = 5.6 * unit
            let earPath = CGMutablePath()
            earPath.move(to: CGPoint(x: earW * 0.08, y: 0))
            earPath.addQuadCurve(to: CGPoint(x: earW * 0.52, y: earH), control: CGPoint(x: earW * 0.30, y: earH * 0.72))
            earPath.addQuadCurve(to: CGPoint(x: earW * 0.92, y: 0), control: CGPoint(x: earW * 0.74, y: earH * 0.70))
            earPath.closeSubpath()
            let innerPath = CGMutablePath()
            innerPath.move(to: CGPoint(x: earW * 0.30, y: earH * 0.16))
            innerPath.addQuadCurve(to: CGPoint(x: earW * 0.52, y: earH * 0.74), control: CGPoint(x: earW * 0.42, y: earH * 0.52))
            innerPath.addQuadCurve(to: CGPoint(x: earW * 0.72, y: earH * 0.16), control: CGPoint(x: earW * 0.62, y: earH * 0.50))
            innerPath.closeSubpath()
            for (outer, inner, sign) in [(leftEarLayer, leftInnerEarLayer, CGFloat(-1)), (rightEarLayer, rightInnerEarLayer, CGFloat(1))] {
                outer.bounds = CGRect(x: 0, y: 0, width: earW, height: earH)
                outer.anchorPoint = CGPoint(x: 0.5, y: 0.08)
                outer.position = CGPoint(x: cx + sign * bodyW * 0.33, y: headTopY - 0.9 * unit)
                outer.path = earPath
                inner.bounds = outer.bounds
                inner.anchorPoint = outer.anchorPoint
                inner.position = outer.position
                inner.path = innerPath
            }
            leftEarBaseAngle = 0.20
            rightEarBaseAngle = -0.20

            // Long tail curling up the right side
            tailLayer.bounds = CGRect(x: 0, y: 0, width: 9 * unit, height: 10 * unit)
            tailLayer.anchorPoint = CGPoint(x: 0.10, y: 0.16)
            tailLayer.position = CGPoint(x: cx + bodyW * 0.48, y: by + 1.2 * unit)
            let tailPath = CGMutablePath()
            tailPath.move(to: CGPoint(x: 1.2 * unit, y: 1.4 * unit))
            tailPath.addCurve(
                to: CGPoint(x: 7.4 * unit, y: 8.6 * unit),
                control1: CGPoint(x: 4.6 * unit, y: 1.2 * unit),
                control2: CGPoint(x: 8.0 * unit, y: 4.4 * unit)
            )
            tailLayer.path = tailPath
            tailLayer.lineWidth = max(1.4, 2.5 * unit)
            tailLayer.lineCap = .round

        case .dog:
            // Floppy teardrop ears hanging beside the cheeks
            let earW = 6.2 * unit, earH = 10.8 * unit
            let earPath = CGMutablePath()
            earPath.move(to: CGPoint(x: earW * 0.5, y: earH))
            earPath.addCurve(
                to: CGPoint(x: earW * 0.5, y: 0),
                control1: CGPoint(x: earW * 1.02, y: earH * 0.62),
                control2: CGPoint(x: earW * 0.96, y: earH * 0.08)
            )
            earPath.addCurve(
                to: CGPoint(x: earW * 0.5, y: earH),
                control1: CGPoint(x: earW * 0.04, y: earH * 0.08),
                control2: CGPoint(x: earW * -0.02, y: earH * 0.62)
            )
            earPath.closeSubpath()
            let innerPath = CGMutablePath()
            innerPath.addEllipse(in: CGRect(x: earW * 0.26, y: earH * 0.16, width: earW * 0.48, height: earH * 0.58))
            for (outer, inner, sign) in [(leftEarLayer, leftInnerEarLayer, CGFloat(-1)), (rightEarLayer, rightInnerEarLayer, CGFloat(1))] {
                outer.bounds = CGRect(x: 0, y: 0, width: earW, height: earH)
                outer.anchorPoint = CGPoint(x: 0.5, y: 0.94)
                outer.position = CGPoint(x: cx + sign * bodyW * 0.47, y: headTopY - 0.6 * unit)
                outer.path = earPath
                inner.bounds = outer.bounds
                inner.anchorPoint = outer.anchorPoint
                inner.position = outer.position
                inner.path = innerPath
            }
            leftEarBaseAngle = -0.10
            rightEarBaseAngle = 0.10

            // Short happy tail stub on the right
            tailLayer.bounds = CGRect(x: 0, y: 0, width: 7 * unit, height: 7 * unit)
            tailLayer.anchorPoint = CGPoint(x: 0.12, y: 0.20)
            tailLayer.position = CGPoint(x: cx + bodyW * 0.50, y: by + 1.4 * unit)
            let tailPath = CGMutablePath()
            tailPath.move(to: CGPoint(x: 1.0 * unit, y: 1.2 * unit))
            tailPath.addCurve(
                to: CGPoint(x: 5.6 * unit, y: 5.4 * unit),
                control1: CGPoint(x: 2.8 * unit, y: 1.4 * unit),
                control2: CGPoint(x: 5.2 * unit, y: 2.8 * unit)
            )
            tailLayer.path = tailPath
            tailLayer.lineWidth = max(1.6, 3.0 * unit)
            tailLayer.lineCap = .round

        case .bunny:
            // Long upright ears with rounded tips, leaning gently outward
            let earW = 4.8 * unit, earH = 7.0 * unit
            let earPath = CGMutablePath()
            earPath.move(to: CGPoint(x: earW * 0.5, y: 0))
            earPath.addCurve(
                to: CGPoint(x: earW * 0.14, y: earH * 0.55),
                control1: CGPoint(x: earW * 0.04, y: earH * 0.24),
                control2: CGPoint(x: earW * 0.04, y: earH * 0.42)
            )
            earPath.addQuadCurve(to: CGPoint(x: earW * 0.5, y: earH), control: CGPoint(x: earW * 0.20, y: earH * 0.94))
            earPath.addQuadCurve(to: CGPoint(x: earW * 0.86, y: earH * 0.55), control: CGPoint(x: earW * 0.80, y: earH * 0.94))
            earPath.addCurve(
                to: CGPoint(x: earW * 0.5, y: 0),
                control1: CGPoint(x: earW * 0.96, y: earH * 0.42),
                control2: CGPoint(x: earW * 0.96, y: earH * 0.24)
            )
            earPath.closeSubpath()
            let innerPath = CGMutablePath()
            innerPath.addEllipse(in: CGRect(x: earW * 0.30, y: earH * 0.18, width: earW * 0.40, height: earH * 0.62))
            for (outer, inner, sign) in [(leftEarLayer, leftInnerEarLayer, CGFloat(-1)), (rightEarLayer, rightInnerEarLayer, CGFloat(1))] {
                outer.bounds = CGRect(x: 0, y: 0, width: earW, height: earH)
                outer.anchorPoint = CGPoint(x: 0.5, y: 0.06)
                outer.position = CGPoint(x: cx + sign * 4.3 * unit, y: headTopY - 1.1 * unit)
                outer.path = earPath
                inner.bounds = outer.bounds
                inner.anchorPoint = outer.anchorPoint
                inner.position = outer.position
                inner.path = innerPath
            }
            leftEarBaseAngle = 0.15
            rightEarBaseAngle = -0.15

            // Round powder-puff tail on the left
            tailLayer.bounds = CGRect(x: 0, y: 0, width: 5.2 * unit, height: 5.2 * unit)
            tailLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            tailLayer.position = CGPoint(x: cx - bodyW * 0.54, y: by + 2.6 * unit)
            tailLayer.path = CGPath(ellipseIn: tailLayer.bounds, transform: nil)
        }

        // Nose (sits just above the mouth)
        let noseY = by + bodyH * 0.40
        noseLayer.position = CGPoint(x: cx, y: noseY)
        switch shape {
        case .cat:
            noseLayer.bounds = CGRect(x: 0, y: 0, width: 2.2 * unit, height: 1.5 * unit)
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0, y: 2.2 * unit))
            p.addLine(to: CGPoint(x: 1.1 * unit, y: 0.4 * unit))
            p.addLine(to: CGPoint(x: 2.2 * unit, y: 2.2 * unit))
            p.closeSubpath()
            noseLayer.path = p
        case .dog:
            noseLayer.bounds = CGRect(x: 0, y: 0, width: 2.9 * unit, height: 2.0 * unit)
            noseLayer.path = CGPath(ellipseIn: noseLayer.bounds, transform: nil)
        case .bunny:
            noseLayer.bounds = CGRect(x: 0, y: 0, width: 1.8 * unit, height: 1.3 * unit)
            noseLayer.path = CGPath(ellipseIn: noseLayer.bounds, transform: nil)
        }

        // Markings drawn in full-canvas coordinates
        markingLayer.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        markingLayer.position = CGPoint(x: w * 0.5, y: h * 0.5)
        markingLayer.lineWidth = max(0.9, 1.25 * unit)
        markingLayer.lineCap = .round
        let markingPath = CGMutablePath()
        let markingEyeY = by + bodyH * 0.57
        switch shape {
        case .cat:
            // Forehead stripes
            for dx in [-2.0, 0.0, 2.0] {
                let x = cx + CGFloat(dx) * unit
                markingPath.move(to: CGPoint(x: x, y: headTopY - 1.1 * unit))
                markingPath.addLine(to: CGPoint(x: x, y: headTopY - 3.3 * unit))
            }
        case .dog:
            // Soft patch over the left eye
            let spacing = 5.0 * unit
            markingPath.addEllipse(in: CGRect(
                x: cx - spacing - 3.4 * unit,
                y: markingEyeY - 2.6 * unit,
                width: 6.8 * unit,
                height: 5.8 * unit
            ))
        case .bunny:
            break // clean lavender coat, no markings
        }
        markingLayer.path = markingPath

        // Whiskers (cat only): fine lines fanning from beside the nose
        whiskerLayer.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        whiskerLayer.position = CGPoint(x: w * 0.5, y: h * 0.5)
        whiskerLayer.lineWidth = max(0.6, 0.55 * unit)
        whiskerLayer.lineCap = .round
        let whiskerPath = CGMutablePath()
        if shape == .cat {
            for sign in [CGFloat(-1), CGFloat(1)] {
                for dy in [-1.0, 0.0, 1.0] {
                    whiskerPath.move(to: CGPoint(x: cx + sign * 1.8 * unit, y: noseY - 0.2 * unit + CGFloat(dy) * 0.55 * unit))
                    whiskerPath.addLine(to: CGPoint(x: cx + sign * (bodyW * 0.40 + 2.6 * unit), y: noseY - 0.7 * unit + CGFloat(dy) * 1.6 * unit))
                }
            }
        }
        whiskerLayer.path = whiskerPath

        // Eyes (big bongo-style)
        let eyeW = (shape == .dog ? 4.0 : 4.3) * unit
        let eyeH = (shape == .dog ? 4.8 : 5.0) * unit
        let eyeY = by + bodyH * 0.57
        let eyeSpacing = (shape == .dog ? 5.0 : (shape == .bunny ? 4.2 : 4.6)) * unit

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

        // Pupil highlights ride along with the pupil's glance transform
        for highlight in [leftPupilHighlight, rightPupilHighlight] {
            let hlSize = pupilW * 0.34
            highlight.bounds = CGRect(x: 0, y: 0, width: hlSize, height: hlSize)
            highlight.position = CGPoint(x: pupilRect.origin.x + pupilW * 0.64, y: pupilRect.origin.y + pupilH * 0.66)
            highlight.cornerRadius = hlSize * 0.5
        }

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

        blushLeftLayer.path = CGPath(ellipseIn: CGRect(x: cx - eyeSpacing - 3.4 * unit, y: eyeY - 3.1 * unit, width: 3.2 * unit, height: 1.9 * unit), transform: nil)
        blushRightLayer.path = CGPath(ellipseIn: CGRect(x: cx + eyeSpacing + 0.2 * unit, y: eyeY - 3.1 * unit, width: 3.2 * unit, height: 1.9 * unit), transform: nil)

        let mouthR = 1.15 * unit
        mouthLayer.bounds = CGRect(x: 0, y: 0, width: mouthR * 2, height: mouthR * 2.2)
        mouthLayer.position = CGPoint(x: cx, y: by + bodyH * 0.24)
        mouthLayer.path = CGPath(ellipseIn: mouthLayer.bounds, transform: nil)

        // Resting smile arc under the nose
        smileLayer.bounds = CGRect(x: 0, y: 0, width: 6.0 * unit, height: 3.2 * unit)
        smileLayer.position = CGPoint(x: cx, y: by + bodyH * 0.27)
        let smilePath = CGMutablePath()
        smilePath.move(to: CGPoint(x: 6.0 * unit * 0.12, y: 3.2 * unit * 0.78))
        smilePath.addQuadCurve(
            to: CGPoint(x: 6.0 * unit * 0.88, y: 3.2 * unit * 0.78),
            control: CGPoint(x: 6.0 * unit * 0.5, y: 0)
        )
        smileLayer.path = smilePath
        smileLayer.fillColor = nil
        smileLayer.lineWidth = max(0.8, 0.85 * unit)
        smileLayer.lineCap = .round

        // Desk strip the paws hammer (root layer: static while the head bounces)
        deskLayer.bounds = CGRect(x: 0, y: 0, width: 31.0 * unit, height: 2.2 * unit)
        deskLayer.position = CGPoint(x: cx, y: baseY + 0.9 * unit)
        deskLayer.path = CGPath(
            roundedRect: deskLayer.bounds,
            cornerWidth: 1.1 * unit, cornerHeight: 1.1 * unit, transform: nil
        )
        deskLayer.lineWidth = max(0.9, 1.0 * unit)

        // Big front paws; position is the STRUCK resting point on the desk,
        // render() raises them by (1-press) * pawRaise between hits.
        let pawW = 8.0 * unit
        let pawH = 4.6 * unit
        let pawY = by + 1.9 * unit
        let pawOffsetX = 7.2 * unit

        leftPawLayer.bounds = CGRect(x: 0, y: 0, width: pawW, height: pawH)
        leftPawLayer.position = CGPoint(x: cx - pawOffsetX, y: pawY)
        leftPawLayer.path = CGPath(roundedRect: leftPawLayer.bounds, cornerWidth: pawW * 0.42, cornerHeight: pawH * 0.46, transform: nil)
        leftPawLayer.lineWidth = max(0.9, 1.0 * unit)

        rightPawLayer.bounds = CGRect(x: 0, y: 0, width: pawW, height: pawH)
        rightPawLayer.position = CGPoint(x: cx + pawOffsetX, y: pawY)
        rightPawLayer.path = CGPath(roundedRect: rightPawLayer.bounds, cornerWidth: pawW * 0.42, cornerHeight: pawH * 0.46, transform: nil)
        rightPawLayer.lineWidth = max(0.9, 1.0 * unit)

        // Toe beans: two little separations near the top edge of each paw
        let toePath = CGMutablePath()
        for fx in [0.38, 0.62] {
            toePath.move(to: CGPoint(x: pawW * CGFloat(fx), y: pawH * 0.52))
            toePath.addLine(to: CGPoint(x: pawW * CGFloat(fx), y: pawH * 0.84))
        }
        for toe in [leftToeLayer, rightToeLayer] {
            toe.bounds = CGRect(x: 0, y: 0, width: pawW, height: pawH)
            toe.position = CGPoint(x: pawW * 0.5, y: pawH * 0.5)
            toe.path = toePath
            toe.fillColor = nil
            toe.lineWidth = max(0.7, 0.7 * unit)
            toe.lineCap = .round
        }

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
            headLayer.fillColor = ink
            headLayer.strokeColor = halo
            deskLayer.fillColor = ink
            deskLayer.strokeColor = halo
            smileLayer.strokeColor = inverse.copy(alpha: 0.9)
            leftToeLayer.strokeColor = inverse.copy(alpha: 0.8)
            rightToeLayer.strokeColor = inverse.copy(alpha: 0.8)
            leftPupilHighlight.backgroundColor = inverse
            rightPupilHighlight.backgroundColor = inverse
            tuftLayer.fillColor = ink
            tuftLayer.strokeColor = halo
            tuftLayer.lineWidth = max(0.8, bodyLayer.lineWidth * 0.65)
            tuftVeinLayer.strokeColor = inverse

            // Animal identity in template ink/inverse
            for ear in [leftEarLayer, rightEarLayer] {
                ear.fillColor = ink
                ear.strokeColor = halo
            }
            for inner in [leftInnerEarLayer, rightInnerEarLayer] {
                inner.fillColor = inverse.copy(alpha: 0.85)
            }
            noseLayer.fillColor = inverse
            whiskerLayer.fillColor = nil
            whiskerLayer.strokeColor = ink.copy(alpha: 0.85)
            markingLayer.fillColor = inverse.copy(alpha: 0.55)
            markingLayer.strokeColor = inverse.copy(alpha: 0.85)
            if activeShapeVariant == .bunny {
                tailLayer.fillColor = ink
                tailLayer.strokeColor = halo
            } else {
                tailLayer.fillColor = nil
                tailLayer.strokeColor = ink
            }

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
            bodyLayer.fillColor = palette.paw
            bodyLayer.strokeColor = palette.outline
            headLayer.fillColor = palette.body
            headLayer.strokeColor = palette.outline
            deskLayer.fillColor = NSColor(srgbRed: 0.32, green: 0.25, blue: 0.19, alpha: 1.0).cgColor
            deskLayer.strokeColor = palette.outline
            smileLayer.strokeColor = palette.outline.copy(alpha: 0.9)
            leftToeLayer.strokeColor = palette.outline.copy(alpha: 0.75)
            rightToeLayer.strokeColor = palette.outline.copy(alpha: 0.75)
            leftPupilHighlight.backgroundColor = NSColor.white.cgColor
            rightPupilHighlight.backgroundColor = NSColor.white.cgColor
            tuftLayer.fillColor = palette.tuft
            tuftLayer.strokeColor = palette.outline
            tuftLayer.lineWidth = max(1.0, bodyLayer.lineWidth * 0.75)
            tuftVeinLayer.strokeColor = palette.outline.copy(alpha: 0.55)

            for ear in [leftEarLayer, rightEarLayer] {
                ear.fillColor = palette.ear
                ear.strokeColor = palette.outline
            }
            for inner in [leftInnerEarLayer, rightInnerEarLayer] {
                inner.fillColor = palette.earInner
            }
            noseLayer.fillColor = palette.nose
            whiskerLayer.fillColor = nil
            whiskerLayer.strokeColor = palette.outline.copy(alpha: 0.80)
            markingLayer.fillColor = palette.marking.copy(alpha: 0.55)
            markingLayer.strokeColor = palette.marking.copy(alpha: 0.90)
            if activeShapeVariant == .bunny {
                tailLayer.fillColor = palette.ear
                tailLayer.strokeColor = palette.outline
            } else {
                tailLayer.fillColor = nil
                tailLayer.strokeColor = palette.ear
            }

            leftEyeSclera.fillColor = NSColor.white.cgColor
            rightEyeSclera.fillColor = NSColor.white.cgColor
            leftPupil.fillColor = palette.outline
            rightPupil.fillColor = palette.outline

            leftClosedEye.strokeColor = palette.outline
            rightClosedEye.strokeColor = palette.outline
            leftHappyEye.strokeColor = palette.outline
            rightHappyEye.strokeColor = palette.outline
            mouthLayer.fillColor = NSColor(srgbRed: 0.88, green: 0.42, blue: 0.45, alpha: 1.0).cgColor

            blushLeftLayer.fillColor = palette.blush.copy(alpha: 0.65)
            blushRightLayer.fillColor = palette.blush.copy(alpha: 0.65)

            leftPawLayer.fillColor = palette.body
            leftPawLayer.strokeColor = palette.outline
            rightPawLayer.fillColor = palette.body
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

    private func resolveFullColorPalette() -> (body: CGColor, paw: CGColor, outline: CGColor, tuft: CGColor, blush: CGColor, ear: CGColor, earInner: CGColor, nose: CGColor, marking: CGColor) {
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
            NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0).cgColor
        }
        switch selection {
        case .builtIn(.cat):
            // Ginger loaf: warm cream body, sunshine stripes, pink inner ears
            return (
                c(1.00, 0.94, 0.85), c(1.00, 0.87, 0.72), c(0.26, 0.19, 0.17),
                c(0.95, 0.60, 0.29), c(1.00, 0.56, 0.64),
                c(0.95, 0.60, 0.29), c(1.00, 0.76, 0.80), c(1.00, 0.42, 0.51), c(0.91, 0.51, 0.23)
            )
        case .builtIn(.dog):
            // Biscuit puppy: cream coat, chocolate floppy ears, tan eye patch
            return (
                c(0.98, 0.93, 0.86), c(0.94, 0.86, 0.75), c(0.29, 0.20, 0.15),
                c(0.69, 0.49, 0.31), c(1.00, 0.62, 0.62),
                c(0.54, 0.35, 0.20), c(0.85, 0.63, 0.40), c(0.23, 0.16, 0.13), c(0.69, 0.49, 0.31)
            )
        case .builtIn(.bunny):
            // Pudding bunny: lavender-white coat, bubblegum inner ears
            return (
                c(0.95, 0.94, 1.00), c(0.89, 0.86, 1.00), c(0.22, 0.19, 0.29),
                c(0.72, 0.61, 1.00), c(1.00, 0.62, 0.73),
                c(0.78, 0.70, 1.00), c(1.00, 0.69, 0.80), c(1.00, 0.48, 0.66), c(0.80, 0.75, 1.00)
            )
        case .custom(let pack):
            if let vec = pack.manifest.vector {
                let body = Self.cgColor(fromHex: vec.bodyHex) ?? NSColor.white.cgColor
                let outline = Self.cgColor(fromHex: vec.outlineHex) ?? NSColor.black.cgColor
                let tuft = Self.cgColor(fromHex: vec.tuftHex) ?? NSColor.systemGreen.cgColor
                let blush = Self.cgColor(fromHex: vec.blushHex) ?? NSColor.systemPink.cgColor
                return (body, body, outline, tuft, blush, tuft, blush, outline, tuft)
            }
            return (
                NSColor.white.cgColor, NSColor.white.cgColor,
                NSColor.black.cgColor, NSColor.systemGreen.cgColor, NSColor.systemPink.cgColor,
                NSColor.systemGreen.cgColor, NSColor.systemPink.cgColor,
                NSColor.black.cgColor, NSColor.systemGreen.cgColor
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

import AppKit
import CoreGraphics
import QuartzCore
import TewCore

enum PetRenderStyle: Sendable {
    case menuBarAdaptive
    case fullColor
}

/// Pure Core Animation vector & custom-frame renderer for Tew.
/// Used identically on NSStatusBarButton.layer (50x26) and SwiftUI NSViewRepresentable previews.
@MainActor
final class PetLayerRenderer {
    let rootLayer: CALayer
    private let style: PetRenderStyle
    private var canvasSize: CGSize
    private var isDarkAppearance: Bool = false
    private var isMonochrome: Bool = false

    private var selection: SpriteSelection = .builtIn(.cat)
    private var loadedFrames: [String: CGImage] = [:]

    // Scene hierarchy
    private let characterContainer = CALayer()
    private let customFrameLayer = CALayer()

    private let tailLayer = CAShapeLayer()
    private let tailTipLayer = CAShapeLayer()
    private let bodyLayer = CAShapeLayer()
    private let headLayer = CAShapeLayer()
    private let headHighlightLayer = CAShapeLayer()
    private let muzzleLayer = CAShapeLayer()
    private let markingLayer = CAShapeLayer()
    private let whiskerLayer = CAShapeLayer()

    private let leftEarLayer = CAShapeLayer()
    private let rightEarLayer = CAShapeLayer()
    private let leftInnerEarLayer = CAShapeLayer()
    private let rightInnerEarLayer = CAShapeLayer()
    private var leftEarBaseAngle: CGFloat = 0
    private var rightEarBaseAngle: CGFloat = 0

    private let blushLeftLayer = CAShapeLayer()
    private let blushRightLayer = CAShapeLayer()
    private let noseLayer = CAShapeLayer()
    private let smileLayer = CAShapeLayer()
    private let mouthLayer = CAShapeLayer()
    private let tongueLayer = CAShapeLayer()

    private let leftEyeContainer = CALayer()
    private let rightEyeContainer = CALayer()
    private let leftEyeSclera = CAShapeLayer()
    private let rightEyeSclera = CAShapeLayer()
    private let leftPupil = CAShapeLayer()
    private let rightPupil = CAShapeLayer()
    private let leftPupilHighlight = CALayer()
    private let rightPupilHighlight = CALayer()
    private let leftPupilSubHighlight = CALayer()
    private let rightPupilSubHighlight = CALayer()
    private let leftClosedEye = CAShapeLayer()
    private let rightClosedEye = CAShapeLayer()
    private let leftHappyEye = CAShapeLayer()
    private let rightHappyEye = CAShapeLayer()
    private let leftBrowLayer = CAShapeLayer()
    private let rightBrowLayer = CAShapeLayer()

    // Tiny round coding glasses for AI agentWorking state
    private let glassesContainer = CALayer()
    private let glassesFrameLayer = CAShapeLayer()
    private let glassesLensLayer = CAShapeLayer()
    private let glassesGlintLayer = CAShapeLayer()

    // Desk strip + recoil container
    private let deskContainer = CALayer()
    private let deskLayer = CAShapeLayer()
    private let deskHighlightLayer = CAShapeLayer()
    private let deskShadowLayer = CAShapeLayer()

    // Paws + impact puffs + frenzy motion blur
    private let leftPawLayer = CAShapeLayer()
    private let rightPawLayer = CAShapeLayer()
    private let leftToeLayer = CAShapeLayer()
    private let rightToeLayer = CAShapeLayer()
    private let leftPadLayer = CAShapeLayer()
    private let rightPadLayer = CAShapeLayer()
    private let leftPawBlur = CAShapeLayer()
    private let rightPawBlur = CAShapeLayer()
    private let leftImpactLayer = CAShapeLayer()
    private let rightImpactLayer = CAShapeLayer()

    // AI agent laptop with screen glow + animated scrolling code lines
    private let laptopContainer = CALayer()
    private let laptopGlowLayer = CAShapeLayer()
    private let laptopBaseLayer = CAShapeLayer()
    private let laptopScreenLayer = CAShapeLayer()
    private let codeLineLayers: [CAShapeLayer] = [CAShapeLayer(), CAShapeLayer(), CAShapeLayer()]

    // Status & emotional effects
    private let sweatLayer = CAShapeLayer()
    private let amberDotLayer = CAShapeLayer()
    private let amberExclamationLayer = CAShapeLayer()
    private let zLayers: [CATextLayer] = [CATextLayer(), CATextLayer(), CATextLayer()]
    private let sparkLayers: [CAShapeLayer] = (0..<4).map { _ in CAShapeLayer() }
    private let heartLayers: [CAShapeLayer] = (0..<3).map { _ in CAShapeLayer() }

    private var nativeSleepAnimated = false

    init(size: CGSize, scale: CGFloat, style: PetRenderStyle, flipped: Bool = false) {
        self.canvasSize = size
        self.style = style
        self.rootLayer = CALayer()
        rootLayer.frame = CGRect(origin: .zero, size: size)
        // NSStatusBarButton's layer flips sublayer contents vertically
        // relative to NSView hosts; the menu-bar renderer opts into flipped
        // geometry so the pet draws upright there (previews stay unflipped).
        rootLayer.isGeometryFlipped = flipped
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

    func setMonochrome(_ enabled: Bool) {
        guard isMonochrome != enabled else { return }
        isMonochrome = enabled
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
        let sleepFactor = snapshot.sleepProgress

        // Body squash, stretch, bounce, lean, plus gentle chin-on-desk settle during sleep
        let sleepDropY = CGFloat(sleepFactor) * -0.55 * unit
        let offsetY = CGFloat(snapshot.bodyOffsetY) * 9.5 * unit + sleepDropY
        let leanAngle = CGFloat(snapshot.bodyLean) * 0.165
        var bodyTransform = CATransform3DIdentity
        bodyTransform = CATransform3DTranslate(bodyTransform, 0, offsetY, 0)
        bodyTransform = CATransform3DRotate(bodyTransform, leanAngle, 0, 0, 1)
        bodyTransform = CATransform3DScale(bodyTransform, CGFloat(snapshot.scaleX), CGFloat(snapshot.scaleY), 1)
        characterContainer.transform = bodyTransform

        // Subtle desk recoil under paw impacts
        let deskRecoilY = CGFloat(snapshot.deskBounce) * 0.72 * unit
        deskContainer.transform = CATransform3DMakeTranslation(0, deskRecoilY, 0)

        // Custom frame sprite packs
        if case .custom(let pack) = selection, pack.manifest.kind == .frames, let frames = pack.manifest.frames {
            let chosenKey: String
            if sleepFactor > 0.5, let s = frames.sleep {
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

        // Ears follow secondary spring lag + pin slightly back in frenzy + relax in sleep
        let shape = activeShapeVariant
        let earLag = CGFloat(snapshot.tuftAngle) * (shape == .bunny ? 0.52 : (shape == .dog ? 0.46 : 0.38))
        let earPin = CGFloat(snapshot.earPinAmount) * (shape == .dog ? 0.12 : 0.24)
        let earSleepRelax = CGFloat(sleepFactor) * 0.18
        let leftAngle = leftEarBaseAngle + earLag + earPin + earSleepRelax
        let rightAngle = rightEarBaseAngle + earLag - earPin - earSleepRelax
        leftEarLayer.transform = CATransform3DMakeRotation(leftAngle, 0, 0, 1)
        rightEarLayer.transform = CATransform3DMakeRotation(rightAngle, 0, 0, 1)
        leftInnerEarLayer.transform = leftEarLayer.transform
        rightInnerEarLayer.transform = rightEarLayer.transform

        // Expressive tail wag (gentle idle sway, lively wag during typing/petting/celebration, still while asleep)
        let tailEnergy = (1.0 - sleepFactor) * (0.35 + min(1.0, snapshot.intensity) * 0.95 + snapshot.happySquint * 0.8 + snapshot.celebrationAmount * 0.9)
        let tailFreq = 4.2 + min(1.0, snapshot.intensity) * 7.5 + snapshot.happySquint * 4.5
        let tailWag = CGFloat(sin(snapshot.sparkPhase * tailFreq)) * CGFloat(0.11 + tailEnergy * 0.14)
            + CGFloat(snapshot.tuftAngle) * 0.24
        tailLayer.transform = CATransform3DMakeRotation(tailWag, 0, 0, 1)
        tailTipLayer.transform = tailLayer.transform

        // True bongo paw arcs: negative press lifts playfully, positive press slams & flattens on desk
        func pawTransform(press: Double, isLeft: Bool) -> CATransform3D {
            let p = CGFloat(press)
            let tuckX = CGFloat(sleepFactor) * (isLeft ? -0.9 : 0.9) * unit
            let tuckY = CGFloat(sleepFactor) * -0.85 * unit
            let dir: CGFloat = isLeft ? -1 : 1
            if p < 0 {
                // Playful bongo anticipation lift arc
                let lift = -p
                var t = CATransform3DMakeTranslation(tuckX + dir * lift * 0.75 * unit, tuckY + lift * 3.1 * unit, 0)
                t = CATransform3DRotate(t, -dir * lift * 0.28, 0, 0, 1)
                t = CATransform3DScale(t, 1.0 - lift * 0.04, 1.0 + lift * 0.08, 1)
                return t
            } else {
                // Desk slam + squash
                var t = CATransform3DMakeTranslation(tuckX, tuckY - p * 1.55 * unit + deskRecoilY, 0)
                t = CATransform3DScale(t, 1.0 + p * 0.17, 1.0 - p * 0.22, 1)
                return t
            }
        }
        func padOpacity(press: Double) -> Float {
            Float(min(1.0, max(0.0, (press - 0.35) * 2.1)))
        }

        leftPawLayer.transform = pawTransform(press: snapshot.leftPawPress, isLeft: true)
        leftPadLayer.opacity = padOpacity(press: snapshot.leftPawPress)
        leftToeLayer.opacity = 1.0 - leftPadLayer.opacity * 0.85

        if snapshot.agentWaveAmount > 0.08 {
            let waveAngle = CGFloat(sin(snapshot.sparkPhase * 10.5) * 0.42 * snapshot.agentWaveAmount)
            let liftUp = 2.0 * unit + CGFloat(snapshot.agentWaveAmount) * 3.1 * unit
            var wt = CATransform3DMakeTranslation(CGFloat(snapshot.agentWaveAmount) * 5.2 * unit, liftUp, 0)
            wt = CATransform3DRotate(wt, -0.25 + waveAngle, 0, 0, 1)
            rightPawLayer.transform = wt
            rightPadLayer.opacity = 0.85 * Float(snapshot.agentWaveAmount)
            rightToeLayer.opacity = 1.0 - rightPadLayer.opacity * 0.7
        } else {
            rightPawLayer.transform = pawTransform(press: snapshot.rightPawPress, isLeft: false)
            rightPadLayer.opacity = padOpacity(press: snapshot.rightPawPress)
            rightToeLayer.opacity = 1.0 - rightPadLayer.opacity * 0.85
        }

        // Crisp comic impact puffs right beside each paw on desk slam
        updateImpact(layer: leftImpactLayer, strength: snapshot.leftPawImpact, unit: unit)
        updateImpact(layer: rightImpactLayer, strength: snapshot.rightPawImpact, unit: unit)

        // Coding glasses + glowing mini laptop with animated code bars when AI agent is working
        let laptopAlpha = Float(snapshot.agentLaptopAmount)
        laptopContainer.opacity = laptopAlpha
        if laptopAlpha > 0.02 {
            let liftOffset = CGFloat(1.0 - snapshot.agentLaptopAmount) * -2.0 * unit
            laptopContainer.transform = CATransform3DMakeTranslation(0, liftOffset + deskRecoilY * 0.5, 0)
            let glowPulse = Float(0.55 + 0.35 * sin(snapshot.sparkPhase * 4.5))
            laptopGlowLayer.opacity = glowPulse
            for (idx, line) in codeLineLayers.enumerated() {
                let phase = (snapshot.sparkPhase * 2.2 + Double(idx) * 0.33).truncatingRemainder(dividingBy: 1.0)
                let widthScale = CGFloat(0.45 + 0.52 * abs(sin((snapshot.sparkPhase * 1.7 + Double(idx) * 1.1))))
                let scrollY = CGFloat(phase * 1.2) * unit
                var lt = CATransform3DMakeTranslation(0, scrollY, 0)
                lt = CATransform3DScale(lt, widthScale, 1, 1)
                line.transform = lt
                line.opacity = Float(sin(phase * .pi)) * 0.95
            }
        }

        let glassesAlpha = Float(snapshot.glassesAmount)
        glassesContainer.opacity = glassesAlpha
        if glassesAlpha > 0.02 {
            let gScale = CGFloat(0.85 + 0.15 * snapshot.glassesAmount)
            glassesContainer.transform = CATransform3DMakeScale(gScale, gScale, 1)
        }

        // Pulsing amber "!" badge when AI agent needs user attention
        let dotAlpha = Float(snapshot.amberDotAmount)
        if dotAlpha > 0.02 {
            let pulse = Float(0.78 + 0.22 * sin(snapshot.sparkPhase * 5.8))
            let pop = CGFloat(0.92 + 0.12 * sin(snapshot.sparkPhase * 5.8))
            amberDotLayer.opacity = dotAlpha * pulse
            amberDotLayer.transform = CATransform3DMakeScale(pop, pop, 1)
        } else {
            amberDotLayer.opacity = 0
        }

        // Determined brows + paw blur arcs during frenzy
        leftBrowLayer.opacity = Float(snapshot.pawBlurAmount)
        rightBrowLayer.opacity = Float(snapshot.pawBlurAmount)
        let blurAlpha = Float(snapshot.pawBlurAmount)
        leftPawBlur.opacity = blurAlpha * (0.45 + 0.55 * Float(abs(sin(snapshot.sparkPhase * 24.0))))
        rightPawBlur.opacity = blurAlpha * (0.45 + 0.55 * Float(abs(cos(snapshot.sparkPhase * 24.0))))

        // Eyes (open with dual catchlights, closed/sleep arcs, happy ^ ^ squints)
        let openFactor = snapshot.eyeOpenness
        let happyFactor = max(snapshot.happySquint, snapshot.celebrationAmount * 0.85)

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

        let glanceShift = CGFloat(snapshot.eyeGlanceX) * 0.45 * unit
        leftPupil.transform = CATransform3DMakeTranslation(glanceShift, 0, 0)
        rightPupil.transform = CATransform3DMakeTranslation(glanceShift, 0, 0)

        leftClosedEye.opacity = showClosed
        rightClosedEye.opacity = showClosed
        leftHappyEye.opacity = showHappy
        rightHappyEye.opacity = showHappy

        // Soft rosy cheeks (always a tiny warm hint when awake, brighter when petted/typing)
        let baseBlush = (isMonochrome && style == .menuBarAdaptive) ? 0.0 : 0.28
        let blushOpacity = Float(max(baseBlush, max(happyFactor * 0.92, snapshot.intensity * 0.45))) * (1.0 - Float(sleepFactor) * 0.5)
        blushLeftLayer.opacity = min(0.88, blushOpacity)
        blushRightLayer.opacity = min(0.88, blushOpacity)

        // Mouth, smile, and cute panting tongue blep
        let mouthOpen = max(
            snapshot.yawnAmount,
            snapshot.windedAmount * (0.55 + 0.35 * abs(sin(snapshot.sparkPhase * 7.0))),
            snapshot.pawBlurAmount * 0.55
        )
        mouthLayer.opacity = Float(min(1.0, mouthOpen * 1.3))
        let mScale = CGFloat(0.45 + 0.8 * mouthOpen)
        mouthLayer.transform = CATransform3DMakeScale(mScale, mScale, 1)

        let tongueVis = snapshot.tongueAmount * (1.0 - sleepFactor) * (1.0 - snapshot.yawnAmount)
        tongueLayer.opacity = Float(min(1.0, tongueVis * 1.25))
        if tongueVis > 0.02 {
            let pantBounce = CGFloat(sin(snapshot.sparkPhase * 11.0)) * 0.14
            tongueLayer.transform = CATransform3DMakeScale(1.0, CGFloat(0.75 + 0.3 * tongueVis) + pantBounce, 1)
        }

        smileLayer.opacity = Float(max(0.0, 1.0 - mouthOpen * 1.1)) * (1.0 - Float(sleepFactor) * 0.35)
        let smileScale = CGFloat(1.0 + happyFactor * 0.25)
        smileLayer.transform = CATransform3DMakeScale(smileScale, smileScale, 1)

        // Sweat drop during frenzy / winded
        let sweatOp = Float(snapshot.sweatAmount)
        sweatLayer.opacity = sweatOp
        if sweatOp > 0.01 {
            let dropCycle = (snapshot.sparkPhase * 1.5).truncatingRemainder(dividingBy: 1.0)
            sweatLayer.transform = CATransform3DMakeTranslation(0, CGFloat(-dropCycle * 2.4 * unit), 0)
        }

        updateSleepZs(opacity: Float(sleepFactor), phase: snapshot.sleepZPhase, unit: unit)
        updateHearts(strength: Float(snapshot.pettedHeartAmount), phase: snapshot.sparkPhase, unit: unit)

        let sparkStrength = max(snapshot.pawBlurAmount * 0.9, snapshot.celebrationAmount)
        updateSparks(strength: Float(sparkStrength), phase: snapshot.sparkPhase, unit: unit, isCelebration: snapshot.celebrationAmount > 0.2)

        CATransaction.commit()
    }

    /// Attaches ultra-low-power native Core Animation keyframes while asleep (0 app timers!).
    func startNativeSleepAnimation(reduceMotion: Bool) {
        guard !nativeSleepAnimated else { return }
        nativeSleepAnimated = true

        let unit = min(canvasSize.width / 34.0, canvasSize.height / 22.0)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        leftPawBlur.opacity = 0
        rightPawBlur.opacity = 0
        leftImpactLayer.opacity = 0
        rightImpactLayer.opacity = 0
        sweatLayer.opacity = 0
        mouthLayer.opacity = 0
        tongueLayer.opacity = 0
        leftEyeSclera.opacity = 0
        rightEyeSclera.opacity = 0
        leftPupil.opacity = 0
        rightPupil.opacity = 0
        leftHappyEye.opacity = 0
        rightHappyEye.opacity = 0
        leftClosedEye.opacity = 1
        rightClosedEye.opacity = 1
        laptopContainer.opacity = 0
        glassesContainer.opacity = 0
        amberDotLayer.opacity = 0
        sparkLayers.forEach { $0.opacity = 0 }
        heartLayers.forEach { $0.opacity = 0 }
        deskContainer.transform = CATransform3DIdentity

        // Rest chin snugly on top of the desk (never protruding below desk)
        characterContainer.transform = CATransform3DConcat(
            CATransform3DMakeScale(1.03, 0.90, 1),
            CATransform3DMakeTranslation(0, -0.55 * unit, 0)
        )
        leftPawLayer.transform = CATransform3DMakeTranslation(-0.9 * unit, -0.85 * unit, 0)
        rightPawLayer.transform = CATransform3DMakeTranslation(0.9 * unit, -0.85 * unit, 0)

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
        breath.values = [0.87, 0.92, 0.87]
        breath.duration = 3.2
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        characterContainer.add(breath, forKey: "sleepBreath")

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

        // Back-to-front animal layering
        characterContainer.addSublayer(tailLayer)
        characterContainer.addSublayer(tailTipLayer)
        characterContainer.addSublayer(bodyLayer)
        characterContainer.addSublayer(leftEarLayer)
        characterContainer.addSublayer(rightEarLayer)
        characterContainer.addSublayer(leftInnerEarLayer)
        characterContainer.addSublayer(rightInnerEarLayer)
        characterContainer.addSublayer(headLayer)
        characterContainer.addSublayer(headHighlightLayer)
        characterContainer.addSublayer(markingLayer)
        characterContainer.addSublayer(muzzleLayer)
        characterContainer.addSublayer(whiskerLayer)
        characterContainer.addSublayer(blushLeftLayer)
        characterContainer.addSublayer(blushRightLayer)
        characterContainer.addSublayer(tongueLayer)
        characterContainer.addSublayer(mouthLayer)
        characterContainer.addSublayer(smileLayer)
        characterContainer.addSublayer(noseLayer)

        characterContainer.addSublayer(leftEyeContainer)
        characterContainer.addSublayer(rightEyeContainer)
        leftEyeContainer.addSublayer(leftEyeSclera)
        leftEyeContainer.addSublayer(leftPupil)
        rightEyeContainer.addSublayer(rightEyeSclera)
        rightEyeContainer.addSublayer(rightPupil)
        leftPupil.addSublayer(leftPupilHighlight)
        rightPupil.addSublayer(rightPupilHighlight)
        leftPupil.addSublayer(leftPupilSubHighlight)
        rightPupil.addSublayer(rightPupilSubHighlight)

        characterContainer.addSublayer(leftClosedEye)
        characterContainer.addSublayer(rightClosedEye)
        characterContainer.addSublayer(leftHappyEye)
        characterContainer.addSublayer(rightHappyEye)
        characterContainer.addSublayer(leftBrowLayer)
        characterContainer.addSublayer(rightBrowLayer)

        // Coding glasses ride with the head
        glassesContainer.opacity = 0
        glassesContainer.addSublayer(glassesLensLayer)
        glassesContainer.addSublayer(glassesGlintLayer)
        glassesContainer.addSublayer(glassesFrameLayer)
        characterContainer.addSublayer(glassesContainer)

        characterContainer.addSublayer(sweatLayer)

        // Desk container (recoils subtly on paw slams)
        rootLayer.addSublayer(deskContainer)
        deskContainer.addSublayer(deskLayer)
        deskLayer.addSublayer(deskHighlightLayer)
        deskContainer.addSublayer(deskShadowLayer)

        // Glowing AI agent laptop perched on desk
        laptopContainer.opacity = 0
        laptopContainer.addSublayer(laptopGlowLayer)
        laptopContainer.addSublayer(laptopScreenLayer)
        for line in codeLineLayers {
            laptopScreenLayer.addSublayer(line)
        }
        laptopContainer.addSublayer(laptopBaseLayer)
        rootLayer.addSublayer(laptopContainer)

        // Paws, impact puffs, and frenzy motion arcs
        rootLayer.addSublayer(leftImpactLayer)
        rootLayer.addSublayer(rightImpactLayer)
        rootLayer.addSublayer(leftPawBlur)
        rootLayer.addSublayer(rightPawBlur)
        rootLayer.addSublayer(leftPawLayer)
        rootLayer.addSublayer(rightPawLayer)
        leftPawLayer.addSublayer(leftToeLayer)
        rightPawLayer.addSublayer(rightToeLayer)
        leftPawLayer.addSublayer(leftPadLayer)
        rightPawLayer.addSublayer(rightPadLayer)

        // Amber "Needs You" badge with "!" inside
        amberDotLayer.opacity = 0
        amberDotLayer.addSublayer(amberExclamationLayer)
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

        for heart in heartLayers {
            heart.opacity = 0
            rootLayer.addSublayer(heart)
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
            tailLayer, tailTipLayer, bodyLayer, headLayer, headHighlightLayer,
            muzzleLayer, deskContainer, smileLayer, tongueLayer,
            blushLeftLayer, blushRightLayer, mouthLayer,
            leftEyeContainer, rightEyeContainer, leftClosedEye, rightClosedEye,
            leftHappyEye, rightHappyEye, leftPawLayer, rightPawLayer,
            leftPawBlur, rightPawBlur, leftImpactLayer, rightImpactLayer,
            sweatLayer, leftEarLayer, rightEarLayer, leftInnerEarLayer, rightInnerEarLayer,
            noseLayer, markingLayer, whiskerLayer, leftBrowLayer, rightBrowLayer,
            glassesContainer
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
            default: return .cat
            }
        }
    }

    private func layoutGeometry() {
        let w = canvasSize.width
        let h = canvasSize.height
        let unit = min(w / 34.0, h / 22.0)
        let cx = w * 0.5
        let baseY = h * 0.12

        characterContainer.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        characterContainer.anchorPoint = CGPoint(x: 0.5, y: 0.18)
        characterContainer.position = CGPoint(x: cx, y: h * 0.18)

        deskContainer.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        deskContainer.position = CGPoint(x: cx, y: h * 0.5)

        laptopContainer.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        laptopContainer.position = CGPoint(x: cx, y: h * 0.5)

        customFrameLayer.frame = CGRect(x: w * 0.08, y: h * 0.06, width: w * 0.84, height: h * 0.88)

        let shape = activeShapeVariant
        let bodyW: CGFloat
        let bodyH: CGFloat
        switch shape {
        case .cat:
            bodyW = 20.6 * unit
            bodyH = 12.8 * unit
        case .dog:
            bodyW = 21.4 * unit
            bodyH = 13.4 * unit
        case .bunny:
            bodyW = 19.2 * unit
            bodyH = 12.4 * unit
        }

        let bx = cx - bodyW * 0.5
        let by = baseY + 1.5 * unit
        let headTopY = by + bodyH

        // Organic, plump species-distinct head silhouettes (no rigid boxes!)
        let headPath = CGMutablePath()
        switch shape {
        case .cat:
            // Chubby cheeks, slightly narrower crown
            headPath.move(to: CGPoint(x: cx, y: headTopY))
            headPath.addCurve(
                to: CGPoint(x: bx + bodyW, y: by + bodyH * 0.38),
                control1: CGPoint(x: cx + bodyW * 0.36, y: headTopY),
                control2: CGPoint(x: bx + bodyW + 0.6 * unit, y: headTopY - bodyH * 0.22)
            )
            headPath.addCurve(
                to: CGPoint(x: cx, y: by),
                control1: CGPoint(x: bx + bodyW, y: by + bodyH * 0.04),
                control2: CGPoint(x: cx + bodyW * 0.32, y: by)
            )
            headPath.addCurve(
                to: CGPoint(x: bx, y: by + bodyH * 0.38),
                control1: CGPoint(x: cx - bodyW * 0.32, y: by),
                control2: CGPoint(x: bx, y: by + bodyH * 0.04)
            )
            headPath.addCurve(
                to: CGPoint(x: cx, y: headTopY),
                control1: CGPoint(x: bx - 0.6 * unit, y: headTopY - bodyH * 0.22),
                control2: CGPoint(x: cx - bodyW * 0.36, y: headTopY)
            )
            headPath.closeSubpath()

        case .dog:
            // Plump friendly puppy dome with warm rounded jowls
            headPath.move(to: CGPoint(x: cx, y: headTopY))
            headPath.addCurve(
                to: CGPoint(x: bx + bodyW, y: by + bodyH * 0.36),
                control1: CGPoint(x: cx + bodyW * 0.42, y: headTopY + 0.2 * unit),
                control2: CGPoint(x: bx + bodyW + 0.4 * unit, y: headTopY - bodyH * 0.28)
            )
            headPath.addCurve(
                to: CGPoint(x: cx, y: by),
                control1: CGPoint(x: bx + bodyW + 0.2 * unit, y: by + bodyH * 0.04),
                control2: CGPoint(x: cx + bodyW * 0.36, y: by - 0.1 * unit)
            )
            headPath.addCurve(
                to: CGPoint(x: bx, y: by + bodyH * 0.36),
                control1: CGPoint(x: cx - bodyW * 0.36, y: by - 0.1 * unit),
                control2: CGPoint(x: bx - 0.2 * unit, y: by + bodyH * 0.04)
            )
            headPath.addCurve(
                to: CGPoint(x: cx, y: headTopY),
                control1: CGPoint(x: bx - 0.4 * unit, y: headTopY - bodyH * 0.28),
                control2: CGPoint(x: cx - bodyW * 0.42, y: headTopY + 0.2 * unit)
            )
            headPath.closeSubpath()

        case .bunny:
            // Soft pillowy mochi oval
            headPath.addEllipse(in: CGRect(x: bx, y: by, width: bodyW, height: bodyH))
        }
        headLayer.path = headPath
        headLayer.lineWidth = max(1.0, 1.15 * unit)
        headLayer.lineJoin = .round

        // Soft glossy crown highlight inside the head for depth
        let hlPath = CGMutablePath()
        hlPath.addEllipse(in: CGRect(
            x: cx - bodyW * 0.24,
            y: headTopY - bodyH * 0.23,
            width: bodyW * 0.48,
            height: bodyH * 0.14
        ))
        headHighlightLayer.path = hlPath

        // Cute soft cream muzzle oval around nose/mouth (cat & dog)
        let muzzlePath = CGMutablePath()
        switch shape {
        case .cat:
            muzzlePath.addEllipse(in: CGRect(x: cx - 4.4 * unit, y: by + 1.4 * unit, width: 8.8 * unit, height: 4.9 * unit))
        case .dog:
            muzzlePath.addEllipse(in: CGRect(x: cx - 5.2 * unit, y: by + 1.2 * unit, width: 10.4 * unit, height: 5.8 * unit))
        case .bunny:
            muzzlePath.addEllipse(in: CGRect(x: cx - 3.6 * unit, y: by + 1.4 * unit, width: 7.2 * unit, height: 4.0 * unit))
        }
        muzzleLayer.path = muzzlePath

        // Little torso shoulder curve tucked behind the desk (stays above desk bottom)
        let torsoPath = CGMutablePath()
        torsoPath.addRoundedRect(
            in: CGRect(x: cx - bodyW * 0.40, y: by - 0.1 * unit, width: bodyW * 0.80, height: 3.0 * unit),
            cornerWidth: 1.5 * unit, cornerHeight: 1.5 * unit
        )
        bodyLayer.path = torsoPath
        bodyLayer.lineWidth = max(0.95, 1.05 * unit)

        // MARK: - Expressive Tail (visible on right side!)
        let tailW = 7.0 * unit
        let tailH = 8.0 * unit
        tailLayer.bounds = CGRect(x: 0, y: 0, width: tailW, height: tailH)
        tailLayer.anchorPoint = CGPoint(x: 0.12, y: 0.18)
        tailLayer.position = CGPoint(x: bx + bodyW - 1.4 * unit, y: by + 2.1 * unit)
        tailLayer.lineCap = .round
        tailLayer.lineJoin = .round
        tailTipLayer.bounds = tailLayer.bounds
        tailTipLayer.anchorPoint = tailLayer.anchorPoint
        tailTipLayer.position = tailLayer.position

        let tailPath = CGMutablePath()
        let tailTipPath = CGMutablePath()
        switch shape {
        case .cat:
            // Graceful curled ginger tail with a cream tip
            tailPath.move(to: CGPoint(x: 0.8 * unit, y: 1.4 * unit))
            tailPath.addCurve(
                to: CGPoint(x: 5.0 * unit, y: 6.4 * unit),
                control1: CGPoint(x: 4.6 * unit, y: 1.4 * unit),
                control2: CGPoint(x: 6.4 * unit, y: 4.4 * unit)
            )
            tailLayer.lineWidth = max(2.2, 2.5 * unit)
            tailTipPath.addEllipse(in: CGRect(x: 3.9 * unit, y: 5.3 * unit, width: 2.2 * unit, height: 2.2 * unit))
        case .dog:
            // Fluffy upbeat puppy tail
            tailPath.move(to: CGPoint(x: 0.8 * unit, y: 1.4 * unit))
            tailPath.addQuadCurve(
                to: CGPoint(x: 5.2 * unit, y: 5.6 * unit),
                control: CGPoint(x: 4.8 * unit, y: 2.2 * unit)
            )
            tailLayer.lineWidth = max(2.4, 2.8 * unit)
            tailTipPath.addEllipse(in: CGRect(x: 4.2 * unit, y: 4.6 * unit, width: 2.1 * unit, height: 2.1 * unit))
        case .bunny:
            // Fluffy cotton puff tail
            tailPath.addEllipse(in: CGRect(x: 0.5 * unit, y: 0.9 * unit, width: 3.6 * unit, height: 3.6 * unit))
            tailLayer.lineWidth = max(0.95, 1.05 * unit)
        }
        tailLayer.path = tailPath
        tailTipLayer.path = tailTipPath

        // MARK: - Animal Ears (distinct per species, anchored for spring follow-through)
        switch shape {
        case .cat:
            let earW = 6.2 * unit, earH = 6.8 * unit
            for (outer, inner, sign) in [(leftEarLayer, leftInnerEarLayer, CGFloat(-1)), (rightEarLayer, rightInnerEarLayer, CGFloat(1))] {
                func pt(_ fx: CGFloat, _ fy: CGFloat) -> CGPoint {
                    let x = sign < 0 ? fx * earW : (1 - fx) * earW
                    return CGPoint(x: x, y: fy * earH)
                }
                let earPath = CGMutablePath()
                earPath.move(to: pt(0.06, 0.04))
                earPath.addQuadCurve(to: pt(0.28, 0.98), control: pt(0.02, 0.62))
                earPath.addQuadCurve(to: pt(0.96, 0.34), control: pt(0.68, 0.82))
                earPath.closeSubpath()

                let innerPath = CGMutablePath()
                innerPath.move(to: pt(0.26, 0.22))
                innerPath.addQuadCurve(to: pt(0.38, 0.74), control: pt(0.24, 0.56))
                innerPath.addQuadCurve(to: pt(0.72, 0.38), control: pt(0.58, 0.62))
                innerPath.closeSubpath()

                outer.bounds = CGRect(x: 0, y: 0, width: earW, height: earH)
                outer.anchorPoint = CGPoint(x: 0.5, y: 0.25)
                outer.position = CGPoint(x: cx + sign * 6.0 * unit, y: headTopY - 1.1 * unit)
                outer.path = earPath
                outer.lineWidth = max(1.0, 1.1 * unit)
                outer.lineJoin = .round

                inner.bounds = outer.bounds
                inner.anchorPoint = outer.anchorPoint
                inner.position = outer.position
                inner.path = innerPath
            }
            leftEarBaseAngle = 0.08
            rightEarBaseAngle = -0.08

        case .dog:
            // Warm floppy ears hanging beside cheeks (drawn in front of head edges for cute overlap)
            let earW = 6.0 * unit, earH = 9.8 * unit
            let earPath = CGMutablePath()
            earPath.move(to: CGPoint(x: earW * 0.5, y: earH))
            earPath.addCurve(
                to: CGPoint(x: earW * 0.5, y: 0),
                control1: CGPoint(x: earW * 1.05, y: earH * 0.64),
                control2: CGPoint(x: earW * 0.98, y: earH * 0.06)
            )
            earPath.addCurve(
                to: CGPoint(x: earW * 0.5, y: earH),
                control1: CGPoint(x: earW * 0.02, y: earH * 0.06),
                control2: CGPoint(x: earW * -0.05, y: earH * 0.64)
            )
            earPath.closeSubpath()
            let innerPath = CGMutablePath()
            innerPath.addEllipse(in: CGRect(x: earW * 0.28, y: earH * 0.16, width: earW * 0.44, height: earH * 0.54))

            for (outer, inner, sign) in [(leftEarLayer, leftInnerEarLayer, CGFloat(-1)), (rightEarLayer, rightInnerEarLayer, CGFloat(1))] {
                outer.bounds = CGRect(x: 0, y: 0, width: earW, height: earH)
                outer.anchorPoint = CGPoint(x: 0.5, y: 0.90)
                outer.position = CGPoint(x: cx + sign * (bodyW * 0.48), y: headTopY - 1.4 * unit)
                outer.path = earPath
                outer.lineWidth = max(1.0, 1.1 * unit)

                inner.bounds = outer.bounds
                inner.anchorPoint = outer.anchorPoint
                inner.position = outer.position
                inner.path = innerPath
            }
            leftEarBaseAngle = 0.08
            rightEarBaseAngle = -0.08

        case .bunny:
            // Tall plush bunny ears with slight playful asymmetry!
            let earW = 4.6 * unit, earH = 7.4 * unit
            let earPath = CGMutablePath()
            earPath.move(to: CGPoint(x: earW * 0.5, y: 0))
            earPath.addCurve(
                to: CGPoint(x: earW * 0.12, y: earH * 0.58),
                control1: CGPoint(x: earW * 0.02, y: earH * 0.24),
                control2: CGPoint(x: earW * 0.02, y: earH * 0.44)
            )
            earPath.addQuadCurve(to: CGPoint(x: earW * 0.5, y: earH), control: CGPoint(x: earW * 0.18, y: earH * 0.96))
            earPath.addQuadCurve(to: CGPoint(x: earW * 0.88, y: earH * 0.58), control: CGPoint(x: earW * 0.82, y: earH * 0.96))
            earPath.addCurve(
                to: CGPoint(x: earW * 0.5, y: 0),
                control1: CGPoint(x: earW * 0.98, y: earH * 0.44),
                control2: CGPoint(x: earW * 0.98, y: earH * 0.24)
            )
            earPath.closeSubpath()

            let innerPath = CGMutablePath()
            innerPath.addEllipse(in: CGRect(x: earW * 0.30, y: earH * 0.16, width: earW * 0.40, height: earH * 0.64))

            for (outer, inner, sign) in [(leftEarLayer, leftInnerEarLayer, CGFloat(-1)), (rightEarLayer, rightInnerEarLayer, CGFloat(1))] {
                outer.bounds = CGRect(x: 0, y: 0, width: earW, height: earH)
                outer.anchorPoint = CGPoint(x: 0.5, y: 0.08)
                outer.position = CGPoint(x: cx + sign * 4.2 * unit, y: headTopY - 1.5 * unit)
                outer.path = earPath
                outer.lineWidth = max(1.0, 1.1 * unit)

                inner.bounds = outer.bounds
                inner.anchorPoint = outer.anchorPoint
                inner.position = outer.position
                inner.path = innerPath
            }
            leftEarBaseAngle = 0.12
            rightEarBaseAngle = -0.24 // playful slight tilt on right ear
        }

        // MARK: - Markings & Whiskers
        markingLayer.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        markingLayer.position = CGPoint(x: w * 0.5, y: h * 0.5)
        markingLayer.lineWidth = max(0.95, 1.2 * unit)
        markingLayer.lineCap = .round
        let markingPath = CGMutablePath()
        let eyeY = by + bodyH * 0.53
        switch shape {
        case .cat:
            // Classic ginger tabby forehead stripes (center taller)
            for (dx, len) in [(-1.85, 1.8), (0.0, 2.3), (1.85, 1.8)] {
                let x = cx + CGFloat(dx) * unit
                markingPath.move(to: CGPoint(x: x, y: headTopY - 0.7 * unit))
                markingPath.addLine(to: CGPoint(x: x, y: headTopY - (0.7 + CGFloat(len)) * unit))
            }
            // Tiny tabby cheek dashes
            for sign in [CGFloat(-1), CGFloat(1)] {
                let edgeX = cx + sign * (bodyW * 0.45)
                markingPath.move(to: CGPoint(x: edgeX, y: eyeY - 0.6 * unit))
                markingPath.addLine(to: CGPoint(x: edgeX - sign * 1.4 * unit, y: eyeY - 0.8 * unit))
            }
        case .dog:
            // Cute soft caramel patch over left eye
            let spacing = 4.6 * unit
            markingPath.addEllipse(in: CGRect(
                x: cx - spacing - 2.9 * unit,
                y: eyeY - 2.4 * unit,
                width: 5.8 * unit,
                height: 5.0 * unit
            ))
        case .bunny:
            break
        }
        markingLayer.path = markingPath

        let noseY = by + bodyH * 0.37
        whiskerLayer.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        whiskerLayer.position = CGPoint(x: w * 0.5, y: h * 0.5)
        whiskerLayer.lineWidth = max(0.65, 0.7 * unit)
        whiskerLayer.lineCap = .round
        let whiskerPath = CGMutablePath()
        if shape == .cat {
            for sign in [CGFloat(-1), CGFloat(1)] {
                let startX = cx + sign * (bodyW * 0.42)
                let endX = cx + sign * (bodyW * 0.5 + 2.4 * unit)
                whiskerPath.move(to: CGPoint(x: startX, y: noseY + 0.4 * unit))
                whiskerPath.addLine(to: CGPoint(x: endX, y: noseY + 1.1 * unit))
                whiskerPath.move(to: CGPoint(x: startX, y: noseY - 0.9 * unit))
                whiskerPath.addLine(to: CGPoint(x: endX, y: noseY - 1.6 * unit))
            }
        }
        whiskerLayer.path = whiskerPath

        // MARK: - Nose, Smile, Mouth, Tongue
        noseLayer.position = CGPoint(x: cx, y: noseY)
        switch shape {
        case .cat:
            noseLayer.bounds = CGRect(x: 0, y: 0, width: 2.0 * unit, height: 1.35 * unit)
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0.1 * unit, y: 1.25 * unit))
            p.addQuadCurve(to: CGPoint(x: 1.9 * unit, y: 1.25 * unit), control: CGPoint(x: 1.0 * unit, y: 1.45 * unit))
            p.addLine(to: CGPoint(x: 1.0 * unit, y: 0.12 * unit))
            p.closeSubpath()
            noseLayer.path = p
        case .dog:
            noseLayer.bounds = CGRect(x: 0, y: 0, width: 2.8 * unit, height: 1.9 * unit)
            noseLayer.path = CGPath(ellipseIn: noseLayer.bounds, transform: nil)
        case .bunny:
            noseLayer.bounds = CGRect(x: 0, y: 0, width: 1.6 * unit, height: 1.15 * unit)
            noseLayer.path = CGPath(ellipseIn: noseLayer.bounds, transform: nil)
        }

        // Cute ":3" / "ω" smile for cat & bunny, cheerful arc for dog
        smileLayer.bounds = CGRect(x: 0, y: 0, width: 4.4 * unit, height: 2.0 * unit)
        smileLayer.position = CGPoint(x: cx, y: by + bodyH * 0.25)
        let smilePath = CGMutablePath()
        if shape == .cat || shape == .bunny {
            let mw = 4.4 * unit, mh = 2.0 * unit
            smilePath.move(to: CGPoint(x: mw * 0.10, y: mh * 0.65))
            smilePath.addQuadCurve(to: CGPoint(x: mw * 0.50, y: mh * 0.72), control: CGPoint(x: mw * 0.30, y: mh * 0.12))
            smilePath.addQuadCurve(to: CGPoint(x: mw * 0.90, y: mh * 0.65), control: CGPoint(x: mw * 0.70, y: mh * 0.12))
        } else {
            let mw = 4.4 * unit, mh = 2.0 * unit
            smilePath.move(to: CGPoint(x: mw * 0.12, y: mh * 0.78))
            smilePath.addQuadCurve(to: CGPoint(x: mw * 0.88, y: mh * 0.78), control: CGPoint(x: mw * 0.5, y: 0.05 * mh))
        }
        smileLayer.path = smilePath
        smileLayer.fillColor = nil
        smileLayer.lineWidth = max(0.8, 0.88 * unit)
        smileLayer.lineCap = .round

        let mouthR = 0.95 * unit
        mouthLayer.bounds = CGRect(x: 0, y: 0, width: mouthR * 2, height: mouthR * 2.1)
        mouthLayer.position = CGPoint(x: cx, y: by + bodyH * 0.23)
        mouthLayer.path = CGPath(ellipseIn: mouthLayer.bounds, transform: nil)

        // Cute pink blep tongue (pops out on winded/fast typing)
        let tW = 1.9 * unit, tH = 1.9 * unit
        tongueLayer.bounds = CGRect(x: 0, y: 0, width: tW, height: tH)
        tongueLayer.anchorPoint = CGPoint(x: 0.5, y: 1.0)
        tongueLayer.position = CGPoint(x: cx, y: by + bodyH * 0.25)
        let tPath = CGMutablePath()
        tPath.addRoundedRect(in: CGRect(x: 0, y: 0, width: tW, height: tH), cornerWidth: tW * 0.48, cornerHeight: tW * 0.48)
        tongueLayer.path = tPath
        tongueLayer.lineWidth = max(0.6, 0.65 * unit)
        tongueLayer.opacity = 0

        // MARK: - Glossy Expressive Eyes
        let eyeW = (shape == .dog ? 2.35 : 2.25) * unit
        let eyeH = (shape == .dog ? 3.25 : 3.15) * unit
        let eyeSpacing = (shape == .dog ? 4.5 : 4.2) * unit

        leftEyeContainer.bounds = CGRect(x: 0, y: 0, width: eyeW, height: eyeH)
        leftEyeContainer.position = CGPoint(x: cx - eyeSpacing, y: eyeY)
        rightEyeContainer.bounds = CGRect(x: 0, y: 0, width: eyeW, height: eyeH)
        rightEyeContainer.position = CGPoint(x: cx + eyeSpacing, y: eyeY)

        let scleraPath = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: eyeW, height: eyeH), transform: nil)
        leftEyeSclera.path = scleraPath
        rightEyeSclera.path = scleraPath

        let pupilW = eyeW * 0.94
        let pupilH = eyeH * 0.94
        let pupilRect = CGRect(x: (eyeW - pupilW) * 0.5, y: (eyeH - pupilH) * 0.5, width: pupilW, height: pupilH)
        let pupilPath = CGPath(ellipseIn: pupilRect, transform: nil)
        leftPupil.path = pupilPath
        rightPupil.path = pupilPath

        // Dual anime-minimal sparkle catchlights!
        for (mainHL, subHL) in [(leftPupilHighlight, leftPupilSubHighlight), (rightPupilHighlight, rightPupilSubHighlight)] {
            let hlSize = pupilW * 0.38
            mainHL.bounds = CGRect(x: 0, y: 0, width: hlSize, height: hlSize)
            mainHL.position = CGPoint(x: pupilRect.origin.x + pupilW * 0.64, y: pupilRect.origin.y + pupilH * 0.68)
            mainHL.cornerRadius = hlSize * 0.5

            let subSize = pupilW * 0.20
            subHL.bounds = CGRect(x: 0, y: 0, width: subSize, height: subSize)
            subHL.position = CGPoint(x: pupilRect.origin.x + pupilW * 0.34, y: pupilRect.origin.y + pupilH * 0.30)
            subHL.cornerRadius = subSize * 0.5
        }

        let closedPathL = CGMutablePath()
        closedPathL.move(to: CGPoint(x: cx - eyeSpacing - 1.75 * unit, y: eyeY + 0.1 * unit))
        closedPathL.addQuadCurve(to: CGPoint(x: cx - eyeSpacing + 1.75 * unit, y: eyeY + 0.1 * unit), control: CGPoint(x: cx - eyeSpacing, y: eyeY - 1.55 * unit))
        leftClosedEye.path = closedPathL
        leftClosedEye.fillColor = nil
        leftClosedEye.lineWidth = max(1.1, 1.18 * unit)
        leftClosedEye.lineCap = .round

        let closedPathR = CGMutablePath()
        closedPathR.move(to: CGPoint(x: cx + eyeSpacing - 1.75 * unit, y: eyeY + 0.1 * unit))
        closedPathR.addQuadCurve(to: CGPoint(x: cx + eyeSpacing + 1.75 * unit, y: eyeY + 0.1 * unit), control: CGPoint(x: cx + eyeSpacing, y: eyeY - 1.55 * unit))
        rightClosedEye.path = closedPathR
        rightClosedEye.fillColor = nil
        rightClosedEye.lineWidth = max(1.1, 1.18 * unit)
        rightClosedEye.lineCap = .round

        let happyPathL = CGMutablePath()
        happyPathL.move(to: CGPoint(x: cx - eyeSpacing - 1.85 * unit, y: eyeY - 0.5 * unit))
        happyPathL.addQuadCurve(to: CGPoint(x: cx - eyeSpacing + 1.85 * unit, y: eyeY - 0.5 * unit), control: CGPoint(x: cx - eyeSpacing, y: eyeY + 2.0 * unit))
        leftHappyEye.path = happyPathL
        leftHappyEye.fillColor = nil
        leftHappyEye.lineWidth = max(1.2, 1.25 * unit)
        leftHappyEye.lineCap = .round

        let happyPathR = CGMutablePath()
        happyPathR.move(to: CGPoint(x: cx + eyeSpacing - 1.85 * unit, y: eyeY - 0.5 * unit))
        happyPathR.addQuadCurve(to: CGPoint(x: cx + eyeSpacing + 1.85 * unit, y: eyeY - 0.5 * unit), control: CGPoint(x: cx + eyeSpacing, y: eyeY + 2.0 * unit))
        rightHappyEye.path = happyPathR
        rightHappyEye.fillColor = nil
        rightHappyEye.lineWidth = max(1.2, 1.25 * unit)
        rightHappyEye.lineCap = .round

        // Determined brows (frenzy)
        let browL = CGMutablePath()
        browL.move(to: CGPoint(x: cx - eyeSpacing - 2.1 * unit, y: eyeY + 2.8 * unit))
        browL.addLine(to: CGPoint(x: cx - eyeSpacing + 1.9 * unit, y: eyeY + 1.75 * unit))
        leftBrowLayer.path = browL
        leftBrowLayer.fillColor = nil
        leftBrowLayer.lineWidth = max(0.85, 0.95 * unit)
        leftBrowLayer.lineCap = .round

        let browR = CGMutablePath()
        browR.move(to: CGPoint(x: cx + eyeSpacing + 2.1 * unit, y: eyeY + 2.8 * unit))
        browR.addLine(to: CGPoint(x: cx + eyeSpacing - 1.9 * unit, y: eyeY + 1.75 * unit))
        rightBrowLayer.path = browR
        rightBrowLayer.fillColor = nil
        rightBrowLayer.lineWidth = max(0.85, 0.95 * unit)
        rightBrowLayer.lineCap = .round

        // Tiny round coding glasses (for AI agentWorking)
        glassesContainer.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        glassesContainer.position = CGPoint(x: cx, y: h * 0.5)
        let glassR = 2.65 * unit
        let framePath = CGMutablePath()
        let lensPath = CGMutablePath()
        let glintPath = CGMutablePath()
        for sign in [CGFloat(-1), CGFloat(1)] {
            let gx = cx + sign * eyeSpacing
            let rect = CGRect(x: gx - glassR, y: eyeY - glassR, width: glassR * 2, height: glassR * 2)
            framePath.addEllipse(in: rect)
            lensPath.addEllipse(in: rect)
            // Tiny diagonal screen-reflection glint on each lens
            glintPath.move(to: CGPoint(x: gx - glassR * 0.45, y: eyeY + glassR * 0.10))
            glintPath.addLine(to: CGPoint(x: gx + glassR * 0.10, y: eyeY + glassR * 0.55))
        }
        // Bridge between lenses
        framePath.move(to: CGPoint(x: cx - eyeSpacing + glassR, y: eyeY + 0.15 * unit))
        framePath.addQuadCurve(to: CGPoint(x: cx + eyeSpacing - glassR, y: eyeY + 0.15 * unit), control: CGPoint(x: cx, y: eyeY + 0.75 * unit))
        glassesFrameLayer.path = framePath
        glassesFrameLayer.fillColor = nil
        glassesFrameLayer.lineWidth = max(0.75, 0.85 * unit)
        glassesFrameLayer.lineCap = .round
        glassesLensLayer.path = lensPath
        glassesGlintLayer.path = glintPath
        glassesGlintLayer.fillColor = nil
        glassesGlintLayer.lineWidth = max(0.65, 0.72 * unit)
        glassesGlintLayer.lineCap = .round

        // Warm rosy cheeks
        blushLeftLayer.path = CGPath(ellipseIn: CGRect(x: bx + 1.2 * unit, y: by + bodyH * 0.34 - 0.8 * unit, width: 3.1 * unit, height: 1.75 * unit), transform: nil)
        blushRightLayer.path = CGPath(ellipseIn: CGRect(x: bx + bodyW - 4.3 * unit, y: by + bodyH * 0.34 - 0.8 * unit, width: 3.1 * unit, height: 1.75 * unit), transform: nil)

        // MARK: - Desk Strip
        deskLayer.bounds = CGRect(x: 0, y: 0, width: 30.8 * unit, height: 2.35 * unit)
        deskLayer.position = CGPoint(x: cx, y: baseY + 0.85 * unit)
        deskLayer.path = CGPath(roundedRect: deskLayer.bounds, cornerWidth: 1.1 * unit, cornerHeight: 1.1 * unit, transform: nil)
        deskLayer.lineWidth = max(0.9, 1.0 * unit)

        deskHighlightLayer.bounds = deskLayer.bounds
        deskHighlightLayer.position = CGPoint(x: 30.8 * unit * 0.5, y: 2.35 * unit * 0.5)
        let deskHighlightPath = CGMutablePath()
        deskHighlightPath.move(to: CGPoint(x: 1.6 * unit, y: 1.7 * unit))
        deskHighlightPath.addLine(to: CGPoint(x: 29.2 * unit, y: 1.7 * unit))
        deskHighlightLayer.path = deskHighlightPath
        deskHighlightLayer.fillColor = nil
        deskHighlightLayer.lineWidth = max(0.65, 0.75 * unit)

        deskShadowLayer.bounds = CGRect(x: 0, y: 0, width: bodyW * 0.82, height: 0.9 * unit)
        deskShadowLayer.position = CGPoint(x: cx, y: baseY + 2.05 * unit)
        deskShadowLayer.path = CGPath(ellipseIn: deskShadowLayer.bounds, transform: nil)

        // MARK: - Paws, Toe Beans, Impact Bursts & Frenzy Blur
        let pawW = 7.2 * unit
        let pawH = 3.8 * unit
        let pawY = baseY + 3.0 * unit
        let pawOffsetX = 5.3 * unit

        leftPawLayer.bounds = CGRect(x: 0, y: 0, width: pawW, height: pawH)
        leftPawLayer.position = CGPoint(x: cx - pawOffsetX, y: pawY)
        leftPawLayer.path = CGPath(ellipseIn: leftPawLayer.bounds, transform: nil)
        leftPawLayer.lineWidth = max(0.9, 1.0 * unit)

        rightPawLayer.bounds = CGRect(x: 0, y: 0, width: pawW, height: pawH)
        rightPawLayer.position = CGPoint(x: cx + pawOffsetX, y: pawY)
        rightPawLayer.path = CGPath(ellipseIn: rightPawLayer.bounds, transform: nil)
        rightPawLayer.lineWidth = max(0.9, 1.0 * unit)

        let toePath = CGMutablePath()
        for fx in [0.34, 0.66] {
            toePath.move(to: CGPoint(x: pawW * CGFloat(fx), y: pawH * 0.28))
            toePath.addLine(to: CGPoint(x: pawW * CGFloat(fx), y: pawH * 0.60))
        }
        for toe in [leftToeLayer, rightToeLayer] {
            toe.bounds = CGRect(x: 0, y: 0, width: pawW, height: pawH)
            toe.position = CGPoint(x: pawW * 0.5, y: pawH * 0.5)
            toe.path = toePath
            toe.fillColor = nil
            toe.lineWidth = max(0.7, 0.72 * unit)
            toe.lineCap = .round
        }

        // Cute pink toe-bean pad on slam
        for pad in [leftPadLayer, rightPadLayer] {
            pad.bounds = CGRect(x: 0, y: 0, width: pawW * 0.64, height: pawH * 0.56)
            pad.position = CGPoint(x: pawW * 0.5, y: pawH * 0.48)
            pad.path = CGPath(ellipseIn: pad.bounds, transform: nil)
            pad.opacity = 0
        }

        // Comic impact dashes radiating beside each paw on hit
        let impSize = 6.0 * unit
        for (layer, sign) in [(leftImpactLayer, CGFloat(-1)), (rightImpactLayer, CGFloat(1))] {
            layer.bounds = CGRect(x: 0, y: 0, width: impSize, height: impSize)
            layer.position = CGPoint(x: cx + sign * (pawOffsetX + 4.3 * unit), y: pawY + 0.3 * unit)
            let p = CGMutablePath()
            let ox = sign < 0 ? impSize * 0.8 : impSize * 0.2
            let oy = impSize * 0.35
            for (angleDeg, len) in [(18.0, 2.0), (50.0, 1.7), (-14.0, 1.5)] {
                let rad = CGFloat(angleDeg * .pi / 180.0)
                let dx = sign * cos(rad) * CGFloat(len) * unit
                let dy = sin(rad) * CGFloat(len) * unit
                p.move(to: CGPoint(x: ox + dx * 0.35, y: oy + dy * 0.35))
                p.addLine(to: CGPoint(x: ox + dx, y: oy + dy))
            }
            layer.path = p
            layer.fillColor = nil
            layer.lineWidth = max(0.75, 0.82 * unit)
            layer.lineCap = .round
            layer.opacity = 0
        }

        let blurArcL = CGMutablePath()
        blurArcL.move(to: CGPoint(x: cx - pawOffsetX - 2.3 * unit, y: pawY + 3.2 * unit))
        blurArcL.addQuadCurve(to: CGPoint(x: cx - pawOffsetX + 2.3 * unit, y: pawY + 3.2 * unit), control: CGPoint(x: cx - pawOffsetX, y: pawY + 5.7 * unit))
        leftPawBlur.path = blurArcL
        leftPawBlur.fillColor = nil
        leftPawBlur.lineWidth = max(1.0, 1.1 * unit)
        leftPawBlur.lineCap = .round

        let blurArcR = CGMutablePath()
        blurArcR.move(to: CGPoint(x: cx + pawOffsetX - 2.3 * unit, y: pawY + 3.2 * unit))
        blurArcR.addQuadCurve(to: CGPoint(x: cx + pawOffsetX + 2.3 * unit, y: pawY + 3.2 * unit), control: CGPoint(x: cx + pawOffsetX, y: pawY + 5.7 * unit))
        rightPawBlur.path = blurArcR
        rightPawBlur.fillColor = nil
        rightPawBlur.lineWidth = max(1.0, 1.1 * unit)
        rightPawBlur.lineCap = .round

        // MARK: - Glowing AI Agent Laptop + Code Bars
        let lapW = 10.6 * unit
        let lapH = 1.45 * unit
        laptopBaseLayer.bounds = CGRect(x: 0, y: 0, width: lapW, height: lapH)
        laptopBaseLayer.position = CGPoint(x: cx, y: baseY + 1.55 * unit)
        laptopBaseLayer.path = CGPath(roundedRect: laptopBaseLayer.bounds, cornerWidth: 0.6 * unit, cornerHeight: 0.6 * unit, transform: nil)
        laptopBaseLayer.lineWidth = max(0.7, 0.8 * unit)

        let scrW = 9.0 * unit
        let scrH = 4.5 * unit
        laptopScreenLayer.bounds = CGRect(x: 0, y: 0, width: scrW, height: scrH)
        laptopScreenLayer.anchorPoint = CGPoint(x: 0.5, y: 0.0)
        laptopScreenLayer.position = CGPoint(x: cx, y: baseY + 2.05 * unit)
        laptopScreenLayer.path = CGPath(roundedRect: laptopScreenLayer.bounds, cornerWidth: 0.95 * unit, cornerHeight: 0.95 * unit, transform: nil)
        laptopScreenLayer.lineWidth = max(0.8, 0.85 * unit)

        // Soft glowing halo behind laptop screen
        laptopGlowLayer.bounds = CGRect(x: 0, y: 0, width: scrW * 1.45, height: scrH * 1.45)
        laptopGlowLayer.position = CGPoint(x: cx, y: baseY + 4.3 * unit)
        laptopGlowLayer.path = CGPath(ellipseIn: laptopGlowLayer.bounds, transform: nil)

        // Three tiny glowing code bars inside laptop screen
        for (idx, line) in codeLineLayers.enumerated() {
            let barW = scrW * 0.62
            let barH = max(0.65, 0.68 * unit)
            line.bounds = CGRect(x: 0, y: 0, width: barW, height: barH)
            line.anchorPoint = CGPoint(x: 0.0, y: 0.5)
            line.position = CGPoint(x: scrW * 0.16, y: scrH * (0.24 + CGFloat(idx) * 0.24))
            line.path = CGPath(roundedRect: line.bounds, cornerWidth: barH * 0.5, cornerHeight: barH * 0.5, transform: nil)
        }

        // MARK: - Sweat, Zzz, Sparks, Hearts, Amber "!" Badge
        let swW = 2.5 * unit, swH = 3.7 * unit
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
            z.position = CGPoint(x: cx + bodyW * 0.50 + CGFloat(i) * 1.3 * unit, y: by + bodyH * 0.62)
        }

        // 4-point star sparkles (frenzy / celebration)
        let spS = 2.8 * unit
        let spPath = CGMutablePath()
        let mid = spS * 0.5
        spPath.move(to: CGPoint(x: mid, y: 0))
        spPath.addQuadCurve(to: CGPoint(x: spS, y: mid), control: CGPoint(x: mid * 1.18, y: mid * 0.82))
        spPath.addQuadCurve(to: CGPoint(x: mid, y: spS), control: CGPoint(x: mid * 1.18, y: mid * 1.18))
        spPath.addQuadCurve(to: CGPoint(x: 0, y: mid), control: CGPoint(x: mid * 0.82, y: mid * 1.18))
        spPath.addQuadCurve(to: CGPoint(x: mid, y: 0), control: CGPoint(x: mid * 0.82, y: mid * 0.82))
        spPath.closeSubpath()
        for (i, spark) in sparkLayers.enumerated() {
            spark.bounds = CGRect(x: 0, y: 0, width: spS, height: spS)
            spark.path = spPath
            let angle = Double(i) * (.pi * 0.5) + 0.55
            spark.position = CGPoint(
                x: cx + cos(angle) * 11.8 * unit,
                y: by + bodyH * 0.66 + sin(angle) * 7.2 * unit
            )
        }

        // Floating petting hearts
        let hS = 3.2 * unit
        let hPath = CGMutablePath()
        hPath.move(to: CGPoint(x: hS * 0.5, y: hS * 0.14))
        hPath.addCurve(
            to: CGPoint(x: hS * 0.06, y: hS * 0.66),
            control1: CGPoint(x: hS * 0.18, y: hS * 0.34),
            control2: CGPoint(x: hS * 0.04, y: hS * 0.48)
        )
        hPath.addCurve(
            to: CGPoint(x: hS * 0.5, y: hS * 0.72),
            control1: CGPoint(x: hS * 0.08, y: hS * 0.96),
            control2: CGPoint(x: hS * 0.44, y: hS * 0.96)
        )
        hPath.addCurve(
            to: CGPoint(x: hS * 0.94, y: hS * 0.66),
            control1: CGPoint(x: hS * 0.56, y: hS * 0.96),
            control2: CGPoint(x: hS * 0.92, y: hS * 0.96)
        )
        hPath.addCurve(
            to: CGPoint(x: hS * 0.5, y: hS * 0.14),
            control1: CGPoint(x: hS * 0.96, y: hS * 0.48),
            control2: CGPoint(x: hS * 0.82, y: hS * 0.34)
        )
        hPath.closeSubpath()
        for (i, heart) in heartLayers.enumerated() {
            heart.bounds = CGRect(x: 0, y: 0, width: hS, height: hS)
            heart.path = hPath
            let spreadX = CGFloat(i - 1) * 6.4 * unit
            heart.position = CGPoint(x: cx + spreadX, y: headTopY + 1.4 * unit)
        }

        // Amber "!" alert badge at top-right
        let dotR = 5.4 * unit
        amberDotLayer.bounds = CGRect(x: 0, y: 0, width: dotR, height: dotR)
        amberDotLayer.position = CGPoint(x: w - 4.4 * unit, y: h - 4.4 * unit)
        amberDotLayer.path = CGPath(ellipseIn: amberDotLayer.bounds, transform: nil)
        amberDotLayer.lineWidth = max(0.85, 0.9 * unit)

        amberExclamationLayer.bounds = amberDotLayer.bounds
        amberExclamationLayer.position = CGPoint(x: dotR * 0.5, y: dotR * 0.5)
        let excPath = CGMutablePath()
        excPath.move(to: CGPoint(x: dotR * 0.5, y: dotR * 0.74))
        excPath.addLine(to: CGPoint(x: dotR * 0.5, y: dotR * 0.42))
        excPath.addEllipse(in: CGRect(x: dotR * 0.42, y: dotR * 0.21, width: dotR * 0.16, height: dotR * 0.16))
        amberExclamationLayer.path = excPath
        amberExclamationLayer.lineWidth = max(0.85, 0.9 * unit)
        amberExclamationLayer.lineCap = .round
    }

    private func applyColors(isDark: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
            NSColor(srgbRed: r, green: g, blue: b, alpha: a).cgColor
        }

        let useMono = isMonochrome && style == .menuBarAdaptive

        if useMono {
            let ink = isDark ? c(0.96, 0.96, 0.96, 0.95) : c(0.10, 0.10, 0.10, 0.92)
            let softFill = isDark ? c(0.14, 0.14, 0.14, 0.92) : c(0.98, 0.98, 0.98, 0.92)
            let subtle = isDark ? c(0.96, 0.96, 0.96, 0.22) : c(0.10, 0.10, 0.10, 0.16)

            headLayer.fillColor = softFill
            headLayer.strokeColor = ink
            headHighlightLayer.fillColor = nil
            muzzleLayer.fillColor = nil
            bodyLayer.fillColor = softFill
            bodyLayer.strokeColor = ink
            tailLayer.fillColor = activeShapeVariant == .bunny ? softFill : nil
            tailLayer.strokeColor = ink
            tailTipLayer.fillColor = nil

            for ear in [leftEarLayer, rightEarLayer] {
                ear.fillColor = softFill
                ear.strokeColor = ink
            }
            for inner in [leftInnerEarLayer, rightInnerEarLayer] {
                inner.fillColor = subtle
            }

            noseLayer.fillColor = ink
            whiskerLayer.strokeColor = ink.copy(alpha: 0.7)
            markingLayer.fillColor = subtle
            markingLayer.strokeColor = ink.copy(alpha: 0.28)
            smileLayer.strokeColor = ink
            mouthLayer.fillColor = ink
            tongueLayer.fillColor = subtle
            tongueLayer.strokeColor = ink

            leftEyeSclera.fillColor = softFill
            rightEyeSclera.fillColor = softFill
            leftPupil.fillColor = ink
            rightPupil.fillColor = ink
            leftPupilHighlight.backgroundColor = softFill
            rightPupilHighlight.backgroundColor = softFill
            leftPupilSubHighlight.backgroundColor = softFill
            rightPupilSubHighlight.backgroundColor = softFill

            leftClosedEye.strokeColor = ink
            rightClosedEye.strokeColor = ink
            leftHappyEye.strokeColor = ink
            rightHappyEye.strokeColor = ink
            leftBrowLayer.strokeColor = ink
            rightBrowLayer.strokeColor = ink
            blushLeftLayer.fillColor = subtle
            blushRightLayer.fillColor = subtle

            glassesFrameLayer.strokeColor = ink
            glassesLensLayer.fillColor = subtle
            glassesGlintLayer.strokeColor = ink.copy(alpha: 0.65)

            deskLayer.fillColor = ink.copy(alpha: 0.85)
            deskLayer.strokeColor = ink
            deskHighlightLayer.strokeColor = softFill.copy(alpha: 0.35)
            deskShadowLayer.fillColor = nil

            leftPawLayer.fillColor = softFill
            leftPawLayer.strokeColor = ink
            rightPawLayer.fillColor = softFill
            rightPawLayer.strokeColor = ink
            leftToeLayer.strokeColor = ink.copy(alpha: 0.7)
            rightToeLayer.strokeColor = ink.copy(alpha: 0.7)
            leftPadLayer.fillColor = subtle
            rightPadLayer.fillColor = subtle
            leftPawBlur.strokeColor = ink.copy(alpha: 0.5)
            rightPawBlur.strokeColor = ink.copy(alpha: 0.5)
            leftImpactLayer.strokeColor = ink.copy(alpha: 0.8)
            rightImpactLayer.strokeColor = ink.copy(alpha: 0.8)

            sweatLayer.fillColor = ink.copy(alpha: 0.8)
            laptopBaseLayer.fillColor = ink
            laptopBaseLayer.strokeColor = ink
            laptopScreenLayer.fillColor = softFill
            laptopScreenLayer.strokeColor = ink
            laptopGlowLayer.fillColor = nil
            for line in codeLineLayers { line.fillColor = ink.copy(alpha: 0.85) }

            // Keep amber "!" badge distinct even in monochrome mode so alerts pop!
            amberDotLayer.fillColor = c(0.98, 0.62, 0.08)
            amberDotLayer.strokeColor = softFill
            amberExclamationLayer.strokeColor = c(1, 1, 1)
            amberExclamationLayer.fillColor = c(1, 1, 1)

            for z in zLayers { z.foregroundColor = ink }
            for s in sparkLayers { s.fillColor = ink }
            for h in heartLayers { h.fillColor = ink }

            CATransaction.commit()
            return
        }

        let palette = resolveFullColorPalette()
        let deskFill = isDark ? c(0.56, 0.38, 0.25) : c(0.76, 0.55, 0.37)
        let deskEdge = isDark ? c(0.38, 0.24, 0.15) : c(0.56, 0.37, 0.23)

        headLayer.fillColor = palette.body
        headLayer.strokeColor = palette.outline
        headHighlightLayer.fillColor = c(1.0, 1.0, 1.0, 0.24)
        muzzleLayer.fillColor = palette.muzzle
        bodyLayer.fillColor = palette.body
        bodyLayer.strokeColor = palette.outline

        if activeShapeVariant == .bunny {
            tailLayer.fillColor = palette.tailTip
            tailLayer.strokeColor = palette.outline
            tailTipLayer.fillColor = nil
        } else {
            tailLayer.fillColor = nil
            tailLayer.strokeColor = palette.tail
            tailTipLayer.fillColor = palette.tailTip
        }

        for ear in [leftEarLayer, rightEarLayer] {
            ear.fillColor = palette.ear
            ear.strokeColor = palette.outline
        }
        for inner in [leftInnerEarLayer, rightInnerEarLayer] {
            inner.fillColor = palette.earInner
        }

        noseLayer.fillColor = palette.nose
        whiskerLayer.fillColor = nil
        whiskerLayer.strokeColor = palette.outline.copy(alpha: 0.52)
        markingLayer.fillColor = palette.marking.copy(alpha: 0.52)
        markingLayer.strokeColor = palette.marking.copy(alpha: 0.88)

        leftEyeSclera.fillColor = palette.body
        rightEyeSclera.fillColor = palette.body
        leftPupil.fillColor = c(0.14, 0.10, 0.08)
        rightPupil.fillColor = c(0.14, 0.10, 0.08)
        leftPupilHighlight.backgroundColor = NSColor.white.cgColor
        rightPupilHighlight.backgroundColor = NSColor.white.cgColor
        leftPupilSubHighlight.backgroundColor = NSColor.white.withAlphaComponent(0.75).cgColor
        rightPupilSubHighlight.backgroundColor = NSColor.white.withAlphaComponent(0.75).cgColor

        leftClosedEye.strokeColor = palette.outline
        rightClosedEye.strokeColor = palette.outline
        leftHappyEye.strokeColor = palette.outline
        rightHappyEye.strokeColor = palette.outline
        leftBrowLayer.strokeColor = palette.outline
        rightBrowLayer.strokeColor = palette.outline
        smileLayer.strokeColor = palette.outline.copy(alpha: 0.92)
        mouthLayer.fillColor = c(0.95, 0.45, 0.55)
        tongueLayer.fillColor = c(1.00, 0.56, 0.68)
        tongueLayer.strokeColor = palette.outline.copy(alpha: 0.7)

        blushLeftLayer.fillColor = palette.blush.copy(alpha: 0.58)
        blushRightLayer.fillColor = palette.blush.copy(alpha: 0.58)

        glassesFrameLayer.strokeColor = c(0.18, 0.14, 0.12)
        glassesLensLayer.fillColor = c(0.35, 0.85, 1.00, 0.24)
        glassesGlintLayer.strokeColor = c(1.0, 1.0, 1.0, 0.85)

        deskLayer.fillColor = deskFill
        deskLayer.strokeColor = deskEdge
        deskHighlightLayer.strokeColor = c(1.0, 0.94, 0.84, isDark ? 0.25 : 0.42)
        deskShadowLayer.fillColor = c(0.12, 0.08, 0.06, 0.22)

        leftPawLayer.fillColor = palette.paw
        leftPawLayer.strokeColor = palette.outline
        rightPawLayer.fillColor = palette.paw
        rightPawLayer.strokeColor = palette.outline
        leftToeLayer.strokeColor = palette.outline.copy(alpha: 0.55)
        rightToeLayer.strokeColor = palette.outline.copy(alpha: 0.55)
        leftPadLayer.fillColor = c(1.00, 0.70, 0.78)
        rightPadLayer.fillColor = c(1.00, 0.70, 0.78)
        leftPawBlur.strokeColor = palette.outline.copy(alpha: 0.45)
        rightPawBlur.strokeColor = palette.outline.copy(alpha: 0.45)
        leftImpactLayer.strokeColor = c(1.00, 0.87, 0.56, 0.95)
        rightImpactLayer.strokeColor = c(1.00, 0.87, 0.56, 0.95)

        sweatLayer.fillColor = c(0.42, 0.78, 1.00)

        // Sleek dark-screen glowing aluminum laptop
        laptopBaseLayer.fillColor = c(0.78, 0.81, 0.86)
        laptopBaseLayer.strokeColor = palette.outline
        laptopScreenLayer.fillColor = c(0.09, 0.14, 0.20)
        laptopScreenLayer.strokeColor = palette.outline
        laptopGlowLayer.fillColor = c(0.32, 0.84, 0.98, 0.22)
        let codeColors = [
            c(0.45, 0.92, 0.76), // mint code
            c(1.00, 0.86, 0.48), // warm gold code
            c(0.54, 0.82, 1.00), // sky blue code
        ]
        for (i, line) in codeLineLayers.enumerated() {
            line.fillColor = codeColors[i % codeColors.count]
        }

        amberDotLayer.fillColor = c(1.00, 0.65, 0.10)
        amberDotLayer.strokeColor = c(1.0, 0.92, 0.72, 0.85)
        amberExclamationLayer.strokeColor = c(0.10, 0.07, 0.03)
        amberExclamationLayer.fillColor = c(0.10, 0.07, 0.03)

        for z in zLayers {
            z.foregroundColor = isDark
                ? NSColor(srgbRed: 0.99, green: 0.94, blue: 0.82, alpha: 0.88).cgColor
                : palette.outline
        }
        for s in sparkLayers { s.fillColor = c(1.00, 0.84, 0.34) }
        for h in heartLayers { h.fillColor = c(1.00, 0.44, 0.58) }

        CATransaction.commit()
    }

    private struct PetPalette {
        let body: CGColor
        let muzzle: CGColor
        let paw: CGColor
        let outline: CGColor
        let blush: CGColor
        let ear: CGColor
        let earInner: CGColor
        let nose: CGColor
        let marking: CGColor
        let tail: CGColor
        let tailTip: CGColor
    }

    private func resolveFullColorPalette() -> PetPalette {
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
            NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0).cgColor
        }
        switch selection {
        case .builtIn(.cat):
            // Miso: warm ginger-apricot tabby loaf with cream muzzle & stripes!
            return PetPalette(
                body: c(0.96, 0.69, 0.40),
                muzzle: c(1.00, 0.95, 0.88),
                paw: c(1.00, 0.95, 0.88),
                outline: c(0.24, 0.14, 0.09),
                blush: c(1.00, 0.56, 0.62),
                ear: c(0.94, 0.63, 0.34),
                earInner: c(1.00, 0.74, 0.80),
                nose: c(0.98, 0.52, 0.60),
                marking: c(0.80, 0.44, 0.18),
                tail: c(0.92, 0.62, 0.34),
                tailTip: c(1.00, 0.95, 0.88)
            )
        case .builtIn(.dog):
            // Biscuit: golden-honey puppy with cocoa floppy ears & warm tan eye patch!
            return PetPalette(
                body: c(0.96, 0.82, 0.56),
                muzzle: c(1.00, 0.96, 0.89),
                paw: c(1.00, 0.95, 0.86),
                outline: c(0.23, 0.14, 0.09),
                blush: c(1.00, 0.60, 0.66),
                ear: c(0.55, 0.33, 0.18),
                earInner: c(0.76, 0.52, 0.34),
                nose: c(0.18, 0.11, 0.08),
                marking: c(0.74, 0.49, 0.28),
                tail: c(0.86, 0.66, 0.38),
                tailTip: c(1.00, 0.96, 0.88)
            )
        case .builtIn(.bunny):
            // Pudding: dreamy soft lavender mochi bunny with pastel pink inner ears!
            return PetPalette(
                body: c(0.93, 0.89, 0.99),
                muzzle: c(0.99, 0.98, 1.00),
                paw: c(0.98, 0.96, 1.00),
                outline: c(0.22, 0.16, 0.30),
                blush: c(1.00, 0.64, 0.78),
                ear: c(0.89, 0.84, 0.98),
                earInner: c(0.98, 0.72, 0.85),
                nose: c(0.98, 0.56, 0.72),
                marking: c(0.80, 0.73, 0.94),
                tail: c(0.99, 0.98, 1.00),
                tailTip: c(0.99, 0.98, 1.00)
            )
        case .custom(let pack):
            if let vec = pack.manifest.vector {
                let body = Self.cgColor(fromHex: vec.bodyHex) ?? NSColor.white.cgColor
                let outline = Self.cgColor(fromHex: vec.outlineHex) ?? NSColor.black.cgColor
                let tuft = Self.cgColor(fromHex: vec.tuftHex) ?? NSColor.systemGreen.cgColor
                let blush = Self.cgColor(fromHex: vec.blushHex) ?? NSColor.systemPink.cgColor
                return PetPalette(
                    body: body, muzzle: body, paw: body, outline: outline,
                    blush: blush, ear: tuft, earInner: blush,
                    nose: outline, marking: tuft, tail: tuft, tailTip: body
                )
            }
            return PetPalette(
                body: NSColor.white.cgColor, muzzle: NSColor.white.cgColor, paw: NSColor.white.cgColor,
                outline: NSColor.black.cgColor, blush: NSColor.systemPink.cgColor,
                ear: NSColor.systemGreen.cgColor, earInner: NSColor.systemPink.cgColor,
                nose: NSColor.black.cgColor, marking: NSColor.systemGreen.cgColor,
                tail: NSColor.systemGreen.cgColor, tailTip: NSColor.white.cgColor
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

    private func updateImpact(layer: CAShapeLayer, strength: Double, unit: CGFloat) {
        guard strength > 0.04 else {
            layer.opacity = 0
            return
        }
        let s = CGFloat(strength)
        layer.opacity = Float(min(1.0, strength * 1.2))
        let expand = 0.72 + (1.0 - s) * 0.55
        layer.transform = CATransform3DMakeScale(expand, expand, 1)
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

    private func updateHearts(strength: Float, phase: Double, unit: CGFloat) {
        guard strength > 0.03 else {
            for h in heartLayers { h.opacity = 0 }
            return
        }
        for (i, h) in heartLayers.enumerated() {
            let cycle = ((phase * 1.15) + Double(i) * 0.33).truncatingRemainder(dividingBy: 1.0)
            let fade = sin(cycle * .pi)
            h.opacity = strength * Float(max(0, fade))
            let riseY = CGFloat(cycle * 5.8) * unit
            let swayX = CGFloat(sin(cycle * .pi * 2.0 + Double(i)) * 1.1) * unit
            let scale = CGFloat(0.62 + 0.52 * sin(cycle * .pi))
            var t = CATransform3DMakeTranslation(swayX, riseY, 0)
            t = CATransform3DScale(t, scale, scale, 1)
            h.transform = t
        }
    }

    private func updateSparks(strength: Float, phase: Double, unit: CGFloat, isCelebration: Bool) {
        guard strength > 0.02 else {
            for s in sparkLayers { s.opacity = 0 }
            return
        }
        for (i, s) in sparkLayers.enumerated() {
            let speed = isCelebration ? 2.4 : 4.4
            let cycle = ((phase * speed) + Double(i) * 0.25).truncatingRemainder(dividingBy: 1.0)
            let pulse = sin(cycle * .pi)
            s.opacity = strength * Float(max(0, pulse))
            let scale = CGFloat(0.45 + 0.85 * pulse)
            let lift = CGFloat(cycle * 3.2) * unit
            let spin = CGFloat(cycle * .pi * 0.5)
            var t = CATransform3DMakeTranslation(0, lift, 0)
            t = CATransform3DRotate(t, spin, 0, 0, 1)
            t = CATransform3DScale(t, scale, scale, 1)
            s.transform = t
        }
    }
}

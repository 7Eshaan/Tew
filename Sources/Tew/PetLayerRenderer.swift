import AppKit
import CoreGraphics
import QuartzCore
import TewCore

enum PetRenderStyle: Sendable {
    case menuBarAdaptive
    case fullColor
}

/// Pure Core Animation vector renderer for Tew.
/// Used identically on NSStatusBarButton.layer (34x22) and SwiftUI NSViewRepresentable previews.
@MainActor
final class PetLayerRenderer {
    let rootLayer: CALayer
    private let style: PetRenderStyle
    private var canvasSize: CGSize

    // Scene hierarchy
    private let characterContainer = CALayer()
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

        buildHierarchy(scale: scale)
        layoutGeometry()
        applyColors(isDark: NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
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

        // Leaf tuft spring lag
        tuftLayer.transform = CATransform3DMakeRotation(CGFloat(snapshot.tuftAngle), 0, 0, 1)

        // Left & right paw strikes (raise slightly on anticipation, strike downward onto desk)
        let pawStroke = 3.6 * unit
        let leftLift = CGFloat(snapshot.leftPawPress) * pawStroke
        let rightLift = CGFloat(snapshot.rightPawPress) * pawStroke
        // Paws bounce UP-and-DOWN onto the desk baseline
        leftPawLayer.transform = CATransform3DMakeTranslation(0, -leftLift * 0.65 + (leftLift > 0 ? 1.2 * unit : 0), 0)
        rightPawLayer.transform = CATransform3DMakeTranslation(0, -rightLift * 0.65 + (rightLift > 0 ? 1.2 * unit : 0), 0)

        // Paw blur arcs during frenzy
        let blurAlpha = Float(snapshot.pawBlurAmount)
        leftPawBlur.opacity = blurAlpha * (0.45 + 0.55 * Float(abs(sin(snapshot.sparkPhase * 22.0))))
        rightPawBlur.opacity = blurAlpha * (0.45 + 0.55 * Float(abs(cos(snapshot.sparkPhase * 22.0))))

        // Eyes: open vs closed (sleep/blink) vs happy (^ ^)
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

        // Scale sclera vertically for blinking smoothness
        let eyeScaleY = CGFloat(max(0.12, openFactor))
        leftEyeContainer.transform = CATransform3DMakeScale(1, eyeScaleY, 1)
        rightEyeContainer.transform = CATransform3DMakeScale(1, eyeScaleY, 1)

        // Glance offset
        let glanceShift = CGFloat(snapshot.eyeGlanceX) * 0.9 * unit
        leftPupil.transform = CATransform3DMakeTranslation(glanceShift, 0, 0)
        rightPupil.transform = CATransform3DMakeTranslation(glanceShift, 0, 0)

        leftClosedEye.opacity = showClosed
        rightClosedEye.opacity = showClosed
        leftHappyEye.opacity = showHappy
        rightHappyEye.opacity = showHappy

        // Blush cheeks (petted, happy, or slight warmth during frenzy)
        let blushOpacity = Float(max(happyFactor, snapshot.intensity * 0.25)) * (1.0 - Float(sleepFactor))
        blushLeftLayer.opacity = min(0.85, blushOpacity)
        blushRightLayer.opacity = min(0.85, blushOpacity)

        // Mouth (yawn / winded panting 'o')
        let mouthOpen = max(snapshot.yawnAmount, snapshot.windedAmount * (0.55 + 0.35 * abs(sin(snapshot.sparkPhase * 7.0))))
        mouthLayer.opacity = Float(min(1.0, mouthOpen * 1.3))
        let mScale = CGFloat(0.4 + 0.85 * mouthOpen)
        mouthLayer.transform = CATransform3DMakeScale(mScale, mScale, 1)

        // Sweat drop (frenzy / winded)
        let sweatOp = Float(snapshot.sweatAmount)
        sweatLayer.opacity = sweatOp
        if sweatOp > 0.01 {
            let dropCycle = (snapshot.sparkPhase * 1.4).truncatingRemainder(dividingBy: 1.0)
            sweatLayer.transform = CATransform3DMakeTranslation(0, CGFloat(-dropCycle * 2.5 * unit), 0)
        }

        // Drifting Z's when sleeping
        updateSleepZs(opacity: Float(sleepFactor), phase: snapshot.sleepZPhase, unit: unit)

        // Sparks (frenzy or new personal best)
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
        sparkLayers.forEach { $0.opacity = 0 }
        CATransaction.commit()

        guard !reduceMotion else {
            // Static peaceful sleep pose under Reduce Motion
            for (idx, z) in zLayers.enumerated() {
                z.opacity = idx == 0 ? 0.75 : 0.0
            }
            return
        }

        // Gentle breathing handled by WindowServer GPU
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

        rootLayer.addSublayer(leftPawBlur)
        rootLayer.addSublayer(rightPawBlur)
        rootLayer.addSublayer(leftPawLayer)
        rootLayer.addSublayer(rightPawLayer)

        characterContainer.addSublayer(sweatLayer)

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

    private func updateContentsScale(_ scale: CGFloat, on layer: CALayer) {
        layer.contentsScale = scale
        layer.sublayers?.forEach { updateContentsScale(scale, on: $0) }
    }

    private func layoutGeometry() {
        let w = canvasSize.width
        let h = canvasSize.height
        let unit = min(w / 34.0, h / 22.0)
        let cx = w * 0.5
        let baseY = h * 0.14

        // Character container anchored near bottom-center for natural squash & stretch
        let bodyW = 20.0 * unit
        let bodyH = 14.5 * unit
        characterContainer.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        characterContainer.anchorPoint = CGPoint(x: 0.5, y: 0.18)
        characterContainer.position = CGPoint(x: cx, y: h * 0.18)

        // Original mochi-drop creature silhouette (flat-ish cozy bottom, rounded crown)
        let bx = cx - bodyW * 0.5
        let by = baseY
        let bodyPath = CGMutablePath()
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
        bodyLayer.path = bodyPath
        bodyLayer.lineWidth = max(1.1, 1.25 * unit)

        // Leaf tuft sprouting from crown
        let tuftW = 7.5 * unit
        let tuftH = 6.2 * unit
        tuftLayer.bounds = CGRect(x: 0, y: 0, width: tuftW, height: tuftH)
        tuftLayer.anchorPoint = CGPoint(x: 0.38, y: 0.05)
        tuftLayer.position = CGPoint(x: cx, y: by + bodyH - 0.8 * unit)

        let leafPath = CGMutablePath()
        leafPath.move(to: CGPoint(x: tuftW * 0.38, y: 0))
        leafPath.addQuadCurve(
            to: CGPoint(x: tuftW * 0.92, y: tuftH * 0.92),
            control: CGPoint(x: tuftW * 0.12, y: tuftH * 0.82)
        )
        leafPath.addQuadCurve(
            to: CGPoint(x: tuftW * 0.38, y: 0),
            control: CGPoint(x: tuftW * 0.98, y: tuftH * 0.22)
        )
        tuftLayer.path = leafPath

        let veinPath = CGMutablePath()
        veinPath.move(to: CGPoint(x: tuftW * 0.40, y: tuftH * 0.1))
        veinPath.addQuadCurve(
            to: CGPoint(x: tuftW * 0.78, y: tuftH * 0.72),
            control: CGPoint(x: tuftW * 0.52, y: tuftH * 0.48)
        )
        tuftVeinLayer.path = veinPath
        tuftVeinLayer.fillColor = nil
        tuftVeinLayer.lineWidth = max(0.7, 0.7 * unit)
        tuftVeinLayer.lineCap = .round

        // Big expressive eyes
        let eyeW = 3.5 * unit
        let eyeH = 4.2 * unit
        let eyeY = by + bodyH * 0.50
        let eyeSpacing = 4.1 * unit

        leftEyeContainer.bounds = CGRect(x: 0, y: 0, width: eyeW, height: eyeH)
        leftEyeContainer.position = CGPoint(x: cx - eyeSpacing, y: eyeY)
        rightEyeContainer.bounds = CGRect(x: 0, y: 0, width: eyeW, height: eyeH)
        rightEyeContainer.position = CGPoint(x: cx + eyeSpacing, y: eyeY)

        let scleraRect = CGRect(x: 0, y: 0, width: eyeW, height: eyeH)
        let scleraPath = CGPath(ellipseIn: scleraRect, transform: nil)
        leftEyeSclera.path = scleraPath
        rightEyeSclera.path = scleraPath

        let pupilW = eyeW * 0.52
        let pupilH = eyeH * 0.56
        let pupilRect = CGRect(x: (eyeW - pupilW) * 0.5, y: (eyeH - pupilH) * 0.46, width: pupilW, height: pupilH)
        let pupilPath = CGPath(ellipseIn: pupilRect, transform: nil)
        leftPupil.path = pupilPath
        rightPupil.path = pupilPath

        // Closed eyes (- -)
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

        // Happy eyes (^ ^)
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

        // Cheeks & Mouth
        blushLeftLayer.path = CGPath(ellipseIn: CGRect(x: cx - 7.0 * unit, y: eyeY - 3.3 * unit, width: 2.6 * unit, height: 1.5 * unit), transform: nil)
        blushRightLayer.path = CGPath(ellipseIn: CGRect(x: cx + 4.4 * unit, y: eyeY - 3.3 * unit, width: 2.6 * unit, height: 1.5 * unit), transform: nil)

        let mouthR = 1.6 * unit
        mouthLayer.bounds = CGRect(x: 0, y: 0, width: mouthR * 2, height: mouthR * 2.2)
        mouthLayer.position = CGPoint(x: cx, y: by + bodyH * 0.27)
        mouthLayer.path = CGPath(ellipseIn: mouthLayer.bounds, transform: nil)

        // Two tiny rounded paws flanking lower sides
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

        // Frenzy paw speed blur arcs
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

        // Sweat drop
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

        // Drifting Z text layers
        for (i, z) in zLayers.enumerated() {
            let fontSize = (4.8 + Double(i) * 1.1) * unit
            z.font = NSFont.systemFont(ofSize: fontSize, weight: .bold)
            z.fontSize = fontSize
            z.bounds = CGRect(x: 0, y: 0, width: 9 * unit, height: 9 * unit)
            z.position = CGPoint(x: cx + bodyW * 0.52 + CGFloat(i) * 1.4 * unit, y: by + bodyH * 0.65)
        }

        // Spark diamonds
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
            for z in zLayers { z.foregroundColor = ink }
            for s in sparkLayers { s.fillColor = NSColor.systemYellow.cgColor }

        case .fullColor:
            let outline = NSColor(srgbRed: 0.14, green: 0.18, blue: 0.16, alpha: 1.0).cgColor
            let creamBody = NSColor(srgbRed: 0.96, green: 0.98, blue: 0.93, alpha: 1.0).cgColor
            let pawColor = NSColor(srgbRed: 0.91, green: 0.95, blue: 0.87, alpha: 1.0).cgColor
            let leafGreen = NSColor(srgbRed: 0.25, green: 0.78, blue: 0.44, alpha: 1.0).cgColor
            let leafVein = NSColor(srgbRed: 0.13, green: 0.52, blue: 0.27, alpha: 1.0).cgColor

            bodyLayer.fillColor = creamBody
            bodyLayer.strokeColor = outline
            tuftLayer.fillColor = leafGreen
            tuftLayer.strokeColor = outline
            tuftLayer.lineWidth = max(1.0, bodyLayer.lineWidth * 0.75)
            tuftVeinLayer.strokeColor = leafVein

            leftEyeSclera.fillColor = outline
            rightEyeSclera.fillColor = outline
            leftPupil.fillColor = NSColor.white.cgColor
            rightPupil.fillColor = NSColor.white.cgColor

            leftClosedEye.strokeColor = outline
            rightClosedEye.strokeColor = outline
            leftHappyEye.strokeColor = outline
            rightHappyEye.strokeColor = outline
            mouthLayer.fillColor = NSColor(srgbRed: 0.88, green: 0.42, blue: 0.45, alpha: 1.0).cgColor

            blushLeftLayer.fillColor = NSColor(srgbRed: 1.0, green: 0.58, blue: 0.62, alpha: 0.65).cgColor
            blushRightLayer.fillColor = NSColor(srgbRed: 1.0, green: 0.58, blue: 0.62, alpha: 0.65).cgColor

            leftPawLayer.fillColor = pawColor
            leftPawLayer.strokeColor = outline
            rightPawLayer.fillColor = pawColor
            rightPawLayer.strokeColor = outline
            leftPawBlur.strokeColor = outline.copy(alpha: 0.45)
            rightPawBlur.strokeColor = outline.copy(alpha: 0.45)

            sweatLayer.fillColor = NSColor.systemTeal.cgColor
            for z in zLayers { z.foregroundColor = isDark ? NSColor.white.withAlphaComponent(0.85).cgColor : outline }
            for s in sparkLayers { s.fillColor = NSColor.systemYellow.cgColor }
        }

        CATransaction.commit()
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

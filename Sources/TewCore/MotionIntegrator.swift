import Foundation

/// Tunable physics parameters for secondary motion (squash & stretch, anticipation, tuft lag).
public struct MotionTuning: Sendable, Equatable {
    public var squashStrength: Double = 1.0      // 0.3 ... 1.8
    public var tuftStiffness: Double = 140.0     // spring stiffness
    public var tuftDamping: Double = 11.5        // damping ratio-ish
    public var anticipationStrength: Double = 1.0

    public init(
        squashStrength: Double = 1.0,
        tuftStiffness: Double = 140.0,
        tuftDamping: Double = 11.5,
        anticipationStrength: Double = 1.0
    ) {
        self.squashStrength = squashStrength
        self.tuftStiffness = tuftStiffness
        self.tuftDamping = tuftDamping
        self.anticipationStrength = anticipationStrength
    }

    public static let `default` = MotionTuning()
}

/// Second-order spring integrator for smooth, never-hard-cut pet motion.
public struct MotionIntegrator: Sendable {
    // Body squash/stretch spring (1.0 = rest; <1 = squashed, >1 = stretched)
    public private(set) var scaleY: Double = 1.0
    private var scaleYVel: Double = 0.0

    // Body vertical bounce/anticipation offset (in normalized body-height units, + = up, - = down)
    public private(set) var bodyOffsetY: Double = 0.0
    private var bodyOffsetYVel: Double = 0.0

    // Body horizontal lean (-1 ... +1)
    public private(set) var bodyLean: Double = 0.0
    private var bodyLeanVel: Double = 0.0

    // Leaf tuft angular lag (radians)
    public private(set) var tuftAngle: Double = 0.0
    private var tuftAngleVel: Double = 0.0

    // Left & right paw vertical strike displacement (-0.4 = lifted anticipation, 0 = rest, 1 = slammed down)
    public private(set) var leftPawPress: Double = 0.0
    private var leftPawVel: Double = 0.0

    public private(set) var rightPawPress: Double = 0.0
    private var rightPawVel: Double = 0.0

    // Crisp impact bursts (0...1, decays quickly right after paw hits desk)
    public private(set) var leftPawImpact: Double = 0.0
    public private(set) var rightPawImpact: Double = 0.0

    // Subtle desk recoil under paw impacts (-1...0)
    public private(set) var deskBounce: Double = 0.0
    private var deskBounceVel: Double = 0.0

    public init() {}

    public mutating func triggerPawTap(isLeft: Bool, intensity: Double, tuning: MotionTuning, reduceMotion: Bool) {
        if reduceMotion {
            // Subtle calm dip only, no elastic overshoot
            if isLeft { leftPawPress = max(leftPawPress, 0.55) }
            else { rightPawPress = max(rightPawPress, 0.55) }
            return
        }

        let strength = min(1.5, max(0.35, 0.58 + intensity * 0.65)) * tuning.squashStrength
        let impactPower = min(1.0, 0.45 + intensity * 0.55)
        if isLeft {
            leftPawPress = 1.0
            leftPawVel = -4.8
            leftPawImpact = impactPower
            // Opposite paw lifts playfully into a clear bongo-ready anticipation arc
            if rightPawPress < 0.25 {
                rightPawPress = min(rightPawPress, -0.52)
                rightPawVel = -3.4 * strength
            }
            bodyLeanVel -= 2.6 * strength
            tuftAngleVel += 4.5 * strength // ears/tuft lag opposite initial lean
        } else {
            rightPawPress = 1.0
            rightPawVel = -4.8
            rightPawImpact = impactPower
            if leftPawPress < 0.25 {
                leftPawPress = min(leftPawPress, -0.52)
                leftPawVel = -3.4 * strength
            }
            bodyLeanVel += 2.6 * strength
            tuftAngleVel -= 4.5 * strength
        }

        // Desk micro-bounce & body squash on impact
        deskBounce = min(deskBounce, -0.35 * strength)
        deskBounceVel -= 2.2 * strength
        scaleYVel -= 4.0 * strength
        bodyOffsetYVel -= 1.75 * strength
        tuftAngleVel += (isLeft ? 1.8 : -1.8) * strength
    }

    public mutating func triggerAnticipationDip(tuning: MotionTuning, reduceMotion: Bool) {
        guard !reduceMotion else { return }
        let s = tuning.anticipationStrength
        scaleYVel -= 4.5 * s
        bodyOffsetYVel -= 2.8 * s
        tuftAngleVel -= 2.5 * s
    }

    public mutating func triggerStretchHop(tuning: MotionTuning, reduceMotion: Bool) {
        guard !reduceMotion else { return }
        let s = tuning.anticipationStrength
        scaleYVel += 6.2 * s
        bodyOffsetYVel += 5.0 * s
        tuftAngleVel += 4.8 * s
    }

    public mutating func step(
        dt: TimeInterval,
        targetScaleY: Double,
        targetOffsetY: Double,
        targetLean: Double,
        targetTuftAngle: Double,
        tuning: MotionTuning,
        reduceMotion: Bool
    ) {
        let clampedDt = min(max(dt, 0.001), 0.05)

        if reduceMotion {
            let blend = 1.0 - exp(-clampedDt / 0.14)
            scaleY += (1.0 - scaleY) * blend
            bodyOffsetY += (targetOffsetY * 0.25 - bodyOffsetY) * blend
            bodyLean += (0.0 - bodyLean) * blend
            tuftAngle += (0.0 - tuftAngle) * blend
            leftPawPress += (0.0 - leftPawPress) * blend
            rightPawPress += (0.0 - rightPawPress) * blend
            deskBounce = 0
            leftPawImpact = 0
            rightPawImpact = 0
            scaleYVel = 0; bodyOffsetYVel = 0; bodyLeanVel = 0; tuftAngleVel = 0
            leftPawVel = 0; rightPawVel = 0; deskBounceVel = 0
            return
        }

        // Body squash & stretch spring
        integrateSpring(value: &scaleY, velocity: &scaleYVel, target: targetScaleY, stiffness: 220, damping: 16, dt: clampedDt)
        scaleY = min(1.28, max(0.74, scaleY))

        // Body vertical bounce spring
        integrateSpring(value: &bodyOffsetY, velocity: &bodyOffsetYVel, target: targetOffsetY, stiffness: 190, damping: 14, dt: clampedDt)

        // Body horizontal lean spring
        integrateSpring(value: &bodyLean, velocity: &bodyLeanVel, target: targetLean, stiffness: 160, damping: 13, dt: clampedDt)

        // Ears / tuft spring coupled with body acceleration & lean (secondary follow-through)
        let coupledTargetTuft = targetTuftAngle - bodyLeanVel * 0.038 - bodyOffsetYVel * 0.032
        integrateSpring(
            value: &tuftAngle,
            velocity: &tuftAngleVel,
            target: coupledTargetTuft,
            stiffness: tuning.tuftStiffness,
            damping: tuning.tuftDamping,
            dt: clampedDt
        )
        tuftAngle = min(0.7, max(-0.7, tuftAngle))

        // Left & right paw snappy springs back to 0 (allow playful upward lift arc)
        integrateSpring(value: &leftPawPress, velocity: &leftPawVel, target: 0.0, stiffness: 300, damping: 18, dt: clampedDt)
        leftPawPress = min(1.2, max(-0.85, leftPawPress))

        integrateSpring(value: &rightPawPress, velocity: &rightPawVel, target: 0.0, stiffness: 300, damping: 18, dt: clampedDt)
        rightPawPress = min(1.2, max(-0.85, rightPawPress))

        // Crisp desk recoil spring (stable across 20Hz–60Hz frame steps)
        integrateSpring(value: &deskBounce, velocity: &deskBounceVel, target: 0.0, stiffness: 240, damping: 16, dt: clampedDt)
        deskBounce = min(0.25, max(-1.0, deskBounce))

        // Exponential decay for paw impact puffs
        let impactDecay = exp(-clampedDt / 0.13)
        leftPawImpact *= impactDecay
        rightPawImpact *= impactDecay
        if leftPawImpact < 0.01 { leftPawImpact = 0 }
        if rightPawImpact < 0.01 { rightPawImpact = 0 }
    }

    private func integrateSpring(
        value: inout Double,
        velocity: inout Double,
        target: Double,
        stiffness: Double,
        damping: Double,
        dt: TimeInterval
    ) {
        let force = (target - value) * stiffness
        let accel = force - velocity * damping
        velocity += accel * dt
        value += velocity * dt
    }
}

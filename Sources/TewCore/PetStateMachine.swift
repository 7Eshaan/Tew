import Foundation

public enum PetState: String, Sendable, CaseIterable {
    case sleeping
    case waking
    case idle
    case tappingSlow
    case tappingFast
    case frenzy
    case winded
    case petted
    case newPersonalBest
    case agentWorking
    case agentNeedsYou
    case agentDone

    public var displayName: String {
        switch self {
        case .sleeping: "Sleeping"
        case .waking: "Waking Stretch"
        case .idle: "Idle"
        case .tappingSlow: "Slow Tapping"
        case .tappingFast: "Fast Tapping"
        case .frenzy: "Frenzy"
        case .winded: "Winded Cool-Down"
        case .petted: "Petted"
        case .newPersonalBest: "New Personal Best"
        case .agentWorking: "Agent Working"
        case .agentNeedsYou: "Needs You"
        case .agentDone: "Agent Done"
        }
    }
}

public enum IdleSubAction: Sendable, Equatable {
    case none
    case blink
    case glanceLeft
    case glanceRight
    case yawn
}

public struct PetRenderSnapshot: Sendable, Equatable {
    public var state: PetState
    /// Measured keystroke rate from the activity tracker (keys/sec × 60).
    public var liveKPM: Double
    public var liveKeysPerSecond: Double
    public var intensity: Double          // 0.0 ... 1.0+ continuous
    public var scaleX: Double
    public var scaleY: Double
    public var bodyOffsetY: Double
    public var bodyLean: Double
    public var tuftAngle: Double
    public var leftPawPress: Double
    public var rightPawPress: Double
    public var leftPawImpact: Double      // 0 ... 1 crisp impact puff
    public var rightPawImpact: Double     // 0 ... 1 crisp impact puff
    public var deskBounce: Double         // -1 ... +0.25 subtle desk recoil
    public var eyeOpenness: Double        // 0 = closed, 1 = wide open
    public var eyeGlanceX: Double         // -1 ... +1
    public var yawnAmount: Double         // 0 ... 1
    public var happySquint: Double        // 0 ... 1
    public var pettedHeartAmount: Double  // 0 ... 1 floating hearts when petted
    public var windedAmount: Double       // 0 ... 1
    public var tongueAmount: Double       // 0 ... 1 cute blep/pant when winded or fast
    public var earPinAmount: Double       // 0 ... 1 ears pin slightly back in frenzy
    public var sleepProgress: Double      // 0 ... 1 (0 = awake, 1 = curled asleep)
    public var sleepZPhase: Double        // continuous phase for drifting Zs
    public var pawBlurAmount: Double      // 0 ... 1 in frenzy
    public var sweatAmount: Double        // 0 ... 1 in frenzy / winded
    public var sparkPhase: Double         // 0 ... 1+ in frenzy / PB / hearts / code
    public var celebrationAmount: Double  // 0 ... 1 in newPersonalBest / agentDone
    public var agentLaptopAmount: Double  // 0 ... 1 in agentWorking
    public var glassesAmount: Double      // 0 ... 1 coding glasses in agentWorking
    public var agentWaveAmount: Double    // 0 ... 1 in agentNeedsYou
    public var amberDotAmount: Double     // 0 ... 1 in agentNeedsYou
}

/// Drives pet states, continuous typing rate reaction, sleep/wake lifecycle, and secondary motion.
public final class PetStateMachine: @unchecked Sendable {
    public var sleepTimeoutSeconds: TimeInterval = 120.0
    public var tuning: MotionTuning = .default
    public var reduceMotion: Bool = false
    // NOTE: low-power handling (display-link frame-rate range) lives in the
    // coordinator, which owns the CADisplayLink; the state machine itself
    // only needs reduceMotion.

    /// Current aggregate AI agent lifecycle state (only active when agent tracking is enabled).
    public var agentState: AgentLifecycleState = .idle {
        didSet {
            if agentState == .done && oldValue != .done {
                let now = lastStepTime
                if state == .sleeping { wakeUp(at: now, withInitialTap: nil) }
                timedOverlayKind = .agentDone
                timedOverlayUntil = now + 2.0
                transition(to: .agentDone, at: now)
                motion.triggerAnticipationDip(tuning: tuning, reduceMotion: reduceMotion)
            } else if (agentState == .working || agentState == .needsYou) && state == .sleeping {
                wakeUp(at: lastStepTime, withInitialTap: nil)
            }
        }
    }

    public private(set) var state: PetState = .idle
    public private(set) var activityTracker = TypingActivityTracker()
    public private(set) var motion = MotionIntegrator()

    private var lastStepTime: TimeInterval
    private var stateEnteredAt: TimeInterval
    private var lastActivityTime: TimeInterval
    private var reachedFrenzyRecently: Bool = false
    private var frenzyPeakUntil: TimeInterval = 0

    // Override temporary states (waking, winded, petted, newPersonalBest)
    private var timedOverlayUntil: TimeInterval = 0
    private var timedOverlayKind: PetState?

    // Smooth visual blend channels
    private var sleepBlend: Double = 0.0
    private var happyBlend: Double = 0.0
    private var windedBlend: Double = 0.0
    private var celebrationBlend: Double = 0.0
    private var pawBlurBlend: Double = 0.0
    private var sweatBlend: Double = 0.0
    private var agentLaptopBlend: Double = 0.0
    private var agentWaveBlend: Double = 0.0
    private var tongueBlend: Double = 0.0
    private var earPinBlend: Double = 0.0
    private var laptopTapAccumulator: Double = 0.0
    private var laptopTapLeft: Bool = true

    // Idle micro-behaviors
    private var nextIdleActionAt: TimeInterval
    private var idleActionEndAt: TimeInterval = 0
    private var currentIdleAction: IdleSubAction = .none
    private var yawnAmount: Double = 0.0
    private var eyeOpenness: Double = 1.0
    private var eyeGlanceX: Double = 0.0

    private var continuousPhase: Double = 0.0

    public init(now: TimeInterval = 0, sleepTimeoutSeconds: TimeInterval = 120.0) {
        self.sleepTimeoutSeconds = sleepTimeoutSeconds
        self.lastStepTime = now
        self.stateEnteredAt = now
        self.lastActivityTime = now
        self.nextIdleActionAt = now + 2.4
    }

    /// True when the pet is fully settled in `.sleeping` and app timers/displayLink can pause.
    public var isFullyAsleep: Bool {
        state == .sleeping && sleepBlend > 0.99 && agentState == .idle
    }

    public func recordKeyEvent(_ event: ReducedKeyEvent) {
        lastActivityTime = event.timestamp
        if state == .sleeping {
            wakeUp(at: event.timestamp, withInitialTap: event.category)
            activityTracker.record(event)
            return
        }

        activityTracker.record(event)
        let intensity = min(1.3, activityTracker.smoothedKeysPerSecond / 10.0)

        switch event.category {
        case .leftHand:
            motion.triggerPawTap(isLeft: true, intensity: intensity, tuning: tuning, reduceMotion: reduceMotion)
        case .rightHand:
            motion.triggerPawTap(isLeft: false, intensity: intensity, tuning: tuning, reduceMotion: reduceMotion)
        case .delete:
            // Cute quick double-nudge / head tilt on backspace
            motion.triggerPawTap(isLeft: false, intensity: max(0.45, intensity), tuning: tuning, reduceMotion: reduceMotion)
        case .shortcut:
            // Gentle double-paw tap on shortcut
            motion.triggerPawTap(isLeft: true, intensity: 0.45, tuning: tuning, reduceMotion: reduceMotion)
            motion.triggerPawTap(isLeft: false, intensity: 0.45, tuning: tuning, reduceMotion: reduceMotion)
        }
    }

    public func recordPermissionFreeCounterDelta(_ delta: UInt32, at now: TimeInterval) {
        guard delta > 0 else { return }
        lastActivityTime = now
        if state == .sleeping {
            wakeUp(at: now, withInitialTap: .leftHand)
        }
        let categories = activityTracker.recordCounterDelta(delta, at: now)
        let intensity = min(1.2, activityTracker.smoothedKeysPerSecond / 10.0)
        if let last = categories.last {
            motion.triggerPawTap(isLeft: last == .leftHand, intensity: intensity, tuning: tuning, reduceMotion: reduceMotion)
        }
    }

    public func triggerPetted(at now: TimeInterval) {
        lastActivityTime = now
        if state == .sleeping {
            wakeUp(at: now, withInitialTap: nil)
        }
        timedOverlayKind = .petted
        timedOverlayUntil = now + 1.45
        transition(to: .petted, at: now)
        motion.triggerStretchHop(tuning: tuning, reduceMotion: reduceMotion)
    }

    public func triggerNewPersonalBest(at now: TimeInterval) {
        lastActivityTime = now
        if state == .sleeping {
            wakeUp(at: now, withInitialTap: nil)
        }
        timedOverlayKind = .newPersonalBest
        timedOverlayUntil = now + 1.85
        transition(to: .newPersonalBest, at: now)
        motion.triggerAnticipationDip(tuning: tuning, reduceMotion: reduceMotion)
    }

    public func forceSleep(at now: TimeInterval) {
        activityTracker.reset(at: now)
        timedOverlayKind = nil
        reachedFrenzyRecently = false
        lastActivityTime = now - sleepTimeoutSeconds - 1.0
        transition(to: .sleeping, at: now)
    }

    public func wakeUp(at now: TimeInterval, withInitialTap initialTap: KeyCategory? = nil) {
        lastActivityTime = now
        timedOverlayKind = .waking
        timedOverlayUntil = now + 0.62
        transition(to: .waking, at: now)
        motion.triggerAnticipationDip(tuning: tuning, reduceMotion: reduceMotion)
        if let initialTap {
            motion.triggerPawTap(isLeft: initialTap == .leftHand, intensity: 0.4, tuning: tuning, reduceMotion: reduceMotion)
        }
    }

    @discardableResult
    public func step(at now: TimeInterval) -> PetRenderSnapshot {
        let dt = max(0.001, min(now - lastStepTime, 0.1))
        lastStepTime = now
        continuousPhase += dt

        // 1. Live typing rate from the activity tracker.
        activityTracker.step(dt: dt, at: now)
        let effectiveKPS = activityTracker.smoothedKeysPerSecond
        let effectiveKPM = activityTracker.smoothedKPM

        // 2. State transitions (smooth, priority-ordered)
        if let overlay = timedOverlayKind, now < timedOverlayUntil {
            if state != overlay {
                transition(to: overlay, at: now)
            }
            // Trigger upward stretch mid-way through waking / PB anticipation!
            let elapsed = now - stateEnteredAt
            if overlay == .waking && elapsed > 0.13 && elapsed < 0.13 + dt * 1.5 {
                motion.triggerStretchHop(tuning: tuning, reduceMotion: reduceMotion)
            } else if (overlay == .newPersonalBest || overlay == .agentDone) && elapsed > 0.11 && elapsed < 0.11 + dt * 1.5 {
                motion.triggerStretchHop(tuning: tuning, reduceMotion: reduceMotion)
            }
        } else {
            timedOverlayKind = nil

            if effectiveKPS >= 9.5 { // >= 570 KPM
                reachedFrenzyRecently = true
                frenzyPeakUntil = now + 4.0
                if state != .frenzy { transition(to: .frenzy, at: now) }
            } else if reachedFrenzyRecently && (now - lastActivityTime >= 0.45) && effectiveKPS < 2.2 {
                reachedFrenzyRecently = false
                timedOverlayKind = .winded
                timedOverlayUntil = now + 2.6
                transition(to: .winded, at: now)
            } else if effectiveKPS >= 4.2 { // >= 252 KPM
                if state != .tappingFast { transition(to: .tappingFast, at: now) }
            } else if effectiveKPS > 0.15 { // > 9 KPM
                if state != .tappingSlow { transition(to: .tappingSlow, at: now) }
            } else {
                // Typing stopped or near 0 — check AI agent state before idle/sleep
                if reachedFrenzyRecently && now < frenzyPeakUntil + 2.6 {
                    reachedFrenzyRecently = false
                    timedOverlayKind = .winded
                    timedOverlayUntil = now + 2.6
                    transition(to: .winded, at: now)
                } else if agentState == .needsYou {
                    lastActivityTime = now
                    if state != .agentNeedsYou { transition(to: .agentNeedsYou, at: now) }
                } else if agentState == .working {
                    lastActivityTime = now
                    if state != .agentWorking { transition(to: .agentWorking, at: now) }
                    // Natural coding-burst tapping on the tiny laptop
                    let burstCadence = 3.2 + 2.6 * max(0.0, sin(continuousPhase * 2.1))
                    laptopTapAccumulator += dt * burstCadence
                    while laptopTapAccumulator >= 1.0 {
                        laptopTapAccumulator -= 1.0
                        laptopTapLeft.toggle()
                        motion.triggerPawTap(isLeft: laptopTapLeft, intensity: 0.42, tuning: tuning, reduceMotion: reduceMotion)
                    }
                } else if now - lastActivityTime >= sleepTimeoutSeconds {
                    if state != .sleeping { transition(to: .sleeping, at: now) }
                } else {
                    if state != .idle { transition(to: .idle, at: now) }
                }
            }
        }

        // 3. Smooth channel blending (never hard cut!)
        let blendFast = 1.0 - exp(-dt / 0.14)
        let blendSlow = 1.0 - exp(-dt / 0.35)

        sleepBlend += ((state == .sleeping ? 1.0 : 0.0) - sleepBlend) * blendSlow
        happyBlend += ((state == .petted ? 1.0 : 0.0) - happyBlend) * blendFast
        windedBlend += ((state == .winded ? 1.0 : 0.0) - windedBlend) * blendFast
        celebrationBlend += (((state == .newPersonalBest || state == .agentDone) ? 1.0 : 0.0) - celebrationBlend) * blendFast
        pawBlurBlend += ((state == .frenzy ? 1.0 : 0.0) - pawBlurBlend) * blendFast
        sweatBlend += (((state == .frenzy || state == .winded) ? 1.0 : 0.0) - sweatBlend) * blendFast
        agentLaptopBlend += ((state == .agentWorking ? 1.0 : 0.0) - agentLaptopBlend) * blendFast
        agentWaveBlend += ((agentState == .needsYou && state != .sleeping ? 1.0 : 0.0) - agentWaveBlend) * blendFast
        let targetTongue: Double = (state == .winded) ? 1.0 : (state == .frenzy ? 0.65 : (state == .tappingFast ? 0.25 : 0.0))
        tongueBlend += (targetTongue - tongueBlend) * blendFast
        let targetEarPin: Double = (state == .frenzy) ? 1.0 : (state == .tappingFast ? 0.35 : 0.0)
        earPinBlend += (targetEarPin - earPinBlend) * blendFast

        // 4. Idle micro-animations (blink, glance, yawn)
        updateIdleMicroActions(at: now, dt: dt)

        // 5. Target pose & spring step
        let intensity = min(1.3, effectiveKPS / 10.0)
        var targetScaleY = 1.0
        var targetOffsetY = 0.0
        var targetLean = 0.0
        var targetTuft = 0.0

        switch state {
        case .sleeping:
            let breath = reduceMotion ? 0.0 : sin(continuousPhase * 1.45) * 0.028
            targetScaleY = 0.90 + breath
            targetOffsetY = -0.04
            targetTuft = reduceMotion ? -0.18 : (-0.18 + sin(continuousPhase * 1.45 - 0.6) * 0.04)
        case .waking:
            let p = min(1.0, (now - stateEnteredAt) / 0.62)
            if p < 0.22 {
                // Anticipation dip
                targetScaleY = 0.86
                targetOffsetY = -0.06
            } else if p < 0.72 {
                // Big stretch!
                targetScaleY = 1.16
                targetOffsetY = 0.08
            } else {
                targetScaleY = 1.0
                targetOffsetY = 0.0
            }
        case .idle:
            let breath = reduceMotion ? 0.0 : sin(continuousPhase * 2.2) * 0.022
            targetScaleY = 1.0 + breath - yawnAmount * 0.06
            targetOffsetY = yawnAmount * 0.03
            targetLean = eyeGlanceX * 0.06
            targetTuft = reduceMotion ? 0.0 : sin(continuousPhase * 2.2 - 0.5) * 0.06
        case .tappingSlow, .tappingFast, .frenzy:
            // Continuous rhythmic subtle groove scaled by intensity
            targetScaleY = 1.0 - min(0.08, intensity * 0.06)
            targetTuft = reduceMotion ? 0.0 : sin(continuousPhase * (4.0 + intensity * 6.0)) * (0.04 + intensity * 0.08)
        case .winded:
            let pant = reduceMotion ? 0.0 : sin(continuousPhase * 6.5) * 0.045
            targetScaleY = 0.93 + pant
            targetOffsetY = -0.04 + pant * 0.4
            targetTuft = -0.22 + (reduceMotion ? 0.0 : pant * 0.9)
        case .petted:
            let purr = reduceMotion ? 0.0 : sin(continuousPhase * 10.0) * 0.03
            targetScaleY = 0.94 + purr
            targetLean = reduceMotion ? 0.0 : sin(continuousPhase * 4.5) * 0.14
            targetTuft = reduceMotion ? 0.0 : sin(continuousPhase * 4.5 - 0.4) * 0.18
        case .newPersonalBest, .agentDone:
            let p = min(1.0, (now - stateEnteredAt) / 1.85)
            targetScaleY = p < 0.15 ? 0.84 : (1.0 + sin(p * .pi * 3.0) * 0.09)
            targetOffsetY = p < 0.15 ? -0.06 : max(0.0, sin(p * .pi * 2.5)) * 0.18
        case .agentWorking:
            targetScaleY = 0.97 + (reduceMotion ? 0.0 : sin(continuousPhase * 5.0) * 0.015)
            targetLean = 0.08
            targetTuft = reduceMotion ? 0.0 : sin(continuousPhase * 4.0) * 0.07
        case .agentNeedsYou:
            let bob = reduceMotion ? 0.0 : abs(sin(continuousPhase * 4.5)) * 0.06
            targetScaleY = 1.0 + bob * 0.5
            targetOffsetY = bob
            targetLean = reduceMotion ? 0.0 : -0.10 + sin(continuousPhase * 4.5) * 0.08
            targetTuft = reduceMotion ? 0.0 : sin(continuousPhase * 4.5 - 0.3) * 0.15
        }

        motion.step(
            dt: dt,
            targetScaleY: targetScaleY,
            targetOffsetY: targetOffsetY,
            targetLean: targetLean,
            targetTuftAngle: targetTuft,
            tuning: tuning,
            reduceMotion: reduceMotion
        )

        // Volume-preserving squash & stretch
        let sy = motion.scaleY
        let sx = 1.0 / max(0.75, sqrt(sy))

        // Eye openness combines sleep, blink, and happy squint
        let activeEyeOpen = max(0.0, eyeOpenness * (1.0 - sleepBlend) * (1.0 - happyBlend * 0.85))

        return PetRenderSnapshot(
            state: state,
            liveKPM: effectiveKPM,
            liveKeysPerSecond: effectiveKPS,
            intensity: intensity,
            scaleX: sx,
            scaleY: sy,
            bodyOffsetY: motion.bodyOffsetY,
            bodyLean: motion.bodyLean,
            tuftAngle: motion.tuftAngle,
            leftPawPress: motion.leftPawPress,
            rightPawPress: motion.rightPawPress,
            leftPawImpact: motion.leftPawImpact,
            rightPawImpact: motion.rightPawImpact,
            deskBounce: motion.deskBounce,
            eyeOpenness: activeEyeOpen,
            eyeGlanceX: eyeGlanceX,
            yawnAmount: yawnAmount,
            happySquint: happyBlend,
            pettedHeartAmount: happyBlend,
            windedAmount: windedBlend,
            tongueAmount: tongueBlend,
            earPinAmount: earPinBlend,
            sleepProgress: sleepBlend,
            sleepZPhase: continuousPhase,
            pawBlurAmount: pawBlurBlend,
            sweatAmount: sweatBlend,
            sparkPhase: continuousPhase,
            celebrationAmount: celebrationBlend,
            agentLaptopAmount: agentLaptopBlend,
            glassesAmount: agentLaptopBlend,
            agentWaveAmount: agentWaveBlend,
            amberDotAmount: agentWaveBlend
        )
    }

    private func transition(to newState: PetState, at now: TimeInterval) {
        state = newState
        stateEnteredAt = now
    }

    private func updateIdleMicroActions(at now: TimeInterval, dt: TimeInterval) {
        guard state == .idle || state == .tappingSlow else {
            currentIdleAction = .none
            eyeOpenness += (1.0 - eyeOpenness) * min(1.0, dt * 14.0)
            eyeGlanceX += (0.0 - eyeGlanceX) * min(1.0, dt * 10.0)
            yawnAmount += (0.0 - yawnAmount) * min(1.0, dt * 10.0)
            return
        }

        if now >= nextIdleActionAt && currentIdleAction == .none {
            // Deterministic-ish pleasant cycle without heavy RNG
            let slot = Int(now * 10) % 7
            if state == .idle && slot == 0 {
                currentIdleAction = .yawn
                idleActionEndAt = now + 1.3
                nextIdleActionAt = now + 6.5
            } else if state == .idle && (slot == 1 || slot == 2) {
                currentIdleAction = (slot == 1) ? .glanceLeft : .glanceRight
                idleActionEndAt = now + 1.1
                nextIdleActionAt = now + 4.2
            } else {
                currentIdleAction = .blink
                idleActionEndAt = now + 0.16
                nextIdleActionAt = now + 3.1 + Double(slot) * 0.45
            }
        }

        if currentIdleAction != .none && now >= idleActionEndAt {
            currentIdleAction = .none
        }

        let targetOpen: Double
        let targetGlance: Double
        let targetYawn: Double

        switch currentIdleAction {
        case .none:
            targetOpen = 1.0
            targetGlance = 0.0
            targetYawn = 0.0
        case .blink:
            targetOpen = 0.08
            targetGlance = 0.0
            targetYawn = 0.0
        case .glanceLeft:
            targetOpen = 1.0
            targetGlance = -0.8
            targetYawn = 0.0
        case .glanceRight:
            targetOpen = 1.0
            targetGlance = 0.8
            targetYawn = 0.0
        case .yawn:
            targetOpen = 0.35
            targetGlance = 0.0
            targetYawn = 1.0
        }

        let rate = currentIdleAction == .blink ? 28.0 : 9.0
        let alpha = 1.0 - exp(-dt * rate)
        eyeOpenness += (targetOpen - eyeOpenness) * alpha
        eyeGlanceX += (targetGlance - eyeGlanceX) * alpha
        yawnAmount += (targetYawn - yawnAmount) * alpha
    }
}

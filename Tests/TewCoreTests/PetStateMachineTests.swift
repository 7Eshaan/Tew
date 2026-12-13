import Testing
@testable import TewCore

@Suite("Pet State Machine & Rate Tracking")
struct PetStateMachineTests {
    @Test("Key categorization never inspects characters")
    func keyCategorizationNeverInspectsCharacters() {
        #expect(KeyCategory.classify(keyCode: 0, hasCommandOrControl: false) == .leftHand)
        #expect(KeyCategory.classify(keyCode: 38, hasCommandOrControl: false) == .rightHand)
        #expect(KeyCategory.classify(keyCode: 51, hasCommandOrControl: false) == .delete)
        #expect(KeyCategory.classify(keyCode: 117, hasCommandOrControl: false) == .delete)
        #expect(KeyCategory.classify(keyCode: 0, hasCommandOrControl: true) == .shortcut)
    }

    @Test("Continuous typing rate drives slow -> fast -> frenzy -> winded -> idle")
    func continuousTypingRateAndTransitions() {
        let sm = PetStateMachine(now: 0, sleepTimeoutSeconds: 120)
        #expect(sm.state == .idle)

        var t = 0.0
        for i in 0..<15 {
            t += 0.33
            sm.recordKeyEvent(ReducedKeyEvent(timestamp: t, category: i.isMultiple(of: 2) ? .leftHand : .rightHand))
            _ = sm.step(at: t)
        }
        #expect(sm.state == .tappingSlow)
        let slowKPS = sm.activityTracker.smoothedKeysPerSecond
        #expect(slowKPS > 1.5)
        #expect(slowKPS < 5.0)
        #expect(abs(sm.activityTracker.smoothedKPM - slowKPS * 60.0) < 0.001)

        for i in 0..<25 {
            t += 0.14
            sm.recordKeyEvent(ReducedKeyEvent(timestamp: t, category: i.isMultiple(of: 2) ? .leftHand : .rightHand))
            _ = sm.step(at: t)
        }
        #expect(sm.state == .tappingFast)

        for i in 0..<35 {
            t += 0.08
            sm.recordKeyEvent(ReducedKeyEvent(timestamp: t, category: i.isMultiple(of: 2) ? .leftHand : .rightHand))
            _ = sm.step(at: t)
        }
        #expect(sm.state == .frenzy)

        for _ in 0..<90 {
            t += 0.03
            _ = sm.step(at: t)
        }
        #expect(sm.state == .winded)

        for _ in 0..<120 {
            t += 0.03
            _ = sm.step(at: t)
        }
        #expect(sm.state == .idle)
    }

    @Test("Sleep after configurable idle timeout and waking stretch")
    func sleepAfterConfigurableIdleTimeoutAndWakeStretch() {
        let sm = PetStateMachine(now: 10.0, sleepTimeoutSeconds: 5.0)
        var t = 10.0

        for _ in 0..<250 {
            t += 0.04
            _ = sm.step(at: t)
        }
        #expect(sm.state == .sleeping)
        #expect(sm.isFullyAsleep)

        t += 0.1
        sm.recordKeyEvent(ReducedKeyEvent(timestamp: t, category: .leftHand))
        let wakeSnap = sm.step(at: t)
        #expect(wakeSnap.state == .waking)
        #expect(!sm.isFullyAsleep)
    }

    @Test("Permission-free counter delta wakes and alternates paws")
    func permissionFreeCounterDeltaWakesAndAlternatesPaws() {
        let sm = PetStateMachine(now: 0, sleepTimeoutSeconds: 5.0)
        sm.forceSleep(at: 10.0)
        #expect(sm.state == .sleeping)

        sm.recordPermissionFreeCounterDelta(4, at: 11.0)
        let snap = sm.step(at: 11.016)
        #expect(snap.state == .waking)
        #expect(snap.liveKeysPerSecond > 0.0)
    }

    @Test("Reduce motion suppresses elastic tuft oscillation")
    func reduceMotionSuppressesElasticTuftOscillation() {
        let sm = PetStateMachine(now: 0)
        sm.reduceMotion = true
        sm.recordKeyEvent(ReducedKeyEvent(timestamp: 0.1, category: .leftHand))
        let snap = sm.step(at: 0.12)
        #expect(abs(snap.tuftAngle) < 0.001)
        #expect(abs(snap.scaleY - 1.0) < 0.001)
    }

    @Test("Shortcuts excluded from activity rate")
    func shortcutsExcludedFromActivityRate() {
        var tracker = TypingActivityTracker()
        for i in 0..<20 {
            tracker.record(ReducedKeyEvent(timestamp: Double(i) * 0.05, category: .shortcut))
            tracker.step(dt: 0.05, at: Double(i) * 0.05)
        }
        #expect(tracker.smoothedKeysPerSecond < 0.0001)
    }

    @Test("Paw tap drives impact puff, desk bounce, opposite paw lift, and rhythm bars")
    func pawTapImpactDeskBounceAndRhythmBars() {
        let sm = PetStateMachine(now: 1.0)
        sm.recordKeyEvent(ReducedKeyEvent(timestamp: 1.0, category: .leftHand))
        let snap = sm.step(at: 1.016)
        #expect(snap.leftPawImpact > 0.2)
        #expect(snap.deskBounce < 0.0)
        #expect(snap.rightPawPress < 0.0) // opposite paw lifted in bongo anticipation

        let bars = sm.activityTracker.rhythmBars(count: 10, window: 5.0, at: 1.02)
        #expect(bars.count == 10)
        #expect((bars.last ?? 0) > 0.0)
        #expect(bars.first == 0.0)

        let laterBars = sm.activityTracker.rhythmBars(count: 10, window: 5.0, at: 20.0)
        #expect(laterBars.allSatisfy { $0 == 0.0 })
    }

    @Test("Petting drives floating hearts and agentWorking drives laptop + glasses")
    func pettingHeartsAndAgentGlasses() {
        let sm = PetStateMachine(now: 0)
        sm.triggerPetted(at: 1.0)
        var snap = sm.step(at: 1.05)
        snap = sm.step(at: 1.20)
        #expect(snap.state == .petted)
        #expect(snap.pettedHeartAmount > 0.3)

        sm.agentState = .working
        var t = 2.6
        for _ in 0..<15 {
            t += 0.03
            snap = sm.step(at: t)
        }
        #expect(snap.state == .agentWorking)
        #expect(snap.agentLaptopAmount > 0.5)
        #expect(snap.glassesAmount > 0.5)
    }
}

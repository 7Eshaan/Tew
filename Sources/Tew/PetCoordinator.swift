import AppKit
import Darwin
import Foundation
import QuartzCore
import SwiftUI
import TewCore

@MainActor
final class PetCoordinator: NSObject, ObservableObject {
    let inputMonitor = InputMonitorService()
    let menuBar = MenuBarPetController()
    let stateMachine: PetStateMachine
    let keystrokeCounter: KeystrokeCounter
    let hotkeyManager = GlobalHotkeyManager()
    let spriteManager = SpritePackManager()
    let agentSocket = AgentSocketServer()
    let agentTracker: AgentSessionTracker
    let loginService = LaunchAtLoginService()
    let updateChecker = UpdateChecker()

    private(set) var snapshot: PetRenderSnapshot
    @Published private(set) var uiPetState: PetState
    @Published private(set) var uiLiveKPM: Int
    /// Live in-memory typing cadence bars (20 buckets, 0...1) updated while the island is open.
    @Published private(set) var rhythmBars: [Double] = Array(repeating: 0, count: 20)
    @Published var keystrokeSnapshot: KeystrokeSnapshot
    @Published var agentSnapshot: AgentActivitySnapshot
    @Published var installedAgentHooks: Set<AgentProvider> = []
    @Published private(set) var detectedAgentProviders: [AgentProvider] = []
    @Published var preferences: TewPreferences {
        didSet {
            if !isEphemeral {
                TewStorage.savePreferences(preferences)
            }
            syncPreferencesToSubsystems()
        }
    }
    @Published var isPopoverOpen: Bool = false {
        didSet {
            if isPopoverOpen {
                refreshKeystrokeSnapshot()
                refreshRhythmBars()
                refreshInstalledAgentHooks()
            }
        }
    }
    /// Dynamic Island expanded/collapsed state. Published on the coordinator
    /// so SwiftUI invalidates reliably even while the display link is paused during sleep.
    @Published var islandExpanded: Bool = false

    @Published private(set) var systemReduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    @Published private(set) var systemLowPowerMode: Bool = ProcessInfo.processInfo.isLowPowerModeEnabled

    private let isEphemeral: Bool
    private var displayLink: CADisplayLink?
    private var previewRenderers: [ObjectIdentifier: PetLayerRenderer] = [:]
    private var previewForcedSelections: [ObjectIdentifier: SpriteSelection] = [:]
    private var reduceMotionObserver: NSObjectProtocol?
    private var lowPowerObserver: NSObjectProtocol?

    private var frameCounter: Int = 0
    private var keystrokeDirty: Bool = false
    private var lastKeystrokePersistTime: TimeInterval = 0
    private var lastAgentOverallState: AgentLifecycleState = .idle
    private var countingActiveTask: Task<Void, Never>?
    private var agentSweepTimer: Timer?

    var effectiveReduceMotion: Bool { systemReduceMotion }
    var effectiveLowPowerMode: Bool { systemLowPowerMode }

    var onTogglePopoverRequested: (() -> Void)?
    var onOpenSettingsRequested: (() -> Void)?
    var onOpenShareRequested: (() -> Void)?
    var onOpenAgentsSettingsRequested: (() -> Void)?

    init(ephemeral: Bool = false) {
        self.isEphemeral = ephemeral
        let now = ProcessInfo.processInfo.systemUptime
        let wallNow = Date().timeIntervalSince1970
        let prefs = ephemeral ? TewPreferences() : TewStorage.loadPreferences()
        let persistedKeystrokes = ephemeral ? PersistedKeystrokeStats() : TewStorage.loadKeystrokeStats()
        let persistedAgent = ephemeral ? [:] : TewStorage.loadAgentDailySeconds()
        let counter = KeystrokeCounter(persisted: persistedKeystrokes)
        let aTracker = AgentSessionTracker(persistedDailySeconds: persistedAgent)
        let sm = PetStateMachine(now: now, sleepTimeoutSeconds: prefs.sleepTimeoutSeconds)

        self.preferences = prefs
        self.keystrokeCounter = counter
        self.agentTracker = aTracker
        self.stateMachine = sm
        let initialSnap = sm.step(at: now)
        self.snapshot = initialSnap
        self.uiPetState = initialSnap.state
        self.uiLiveKPM = Int(round(initialSnap.liveKPM))
        self.keystrokeSnapshot = counter.snapshot(at: wallNow)
        self.agentSnapshot = aTracker.snapshot(at: wallNow)
        super.init()

        if !ephemeral && prefs.sleepTimeoutSeconds == 120.0 {
            TewStorage.savePreferences(prefs)
        }
        TewTheme.applyPreset(prefs.themePreset)
        menuBar.setAccentColor(prefs.themePreset == .obsidianCreme ? nil : TewTheme.accentNSColor)
        menuBar.setMonochrome(prefs.monochromeMenuBar)

        refreshInstalledAgentHooks()
        syncPreferencesToSubsystems()
        applyMotionEnvironment()
        wireCallbacks()
        observeSystemSettings()
        ensureDisplayLinkRunning()
    }

    func shutdown() {
        if !isEphemeral {
            persistKeystrokeStatsIfDirty(force: true)
            TewStorage.saveAgentDailySeconds(agentTracker.exportDailySeconds())
        }
        countingActiveTask?.cancel()
        countingActiveTask = nil
        agentSweepTimer?.invalidate()
        agentSweepTimer = nil
        agentSocket.stop()
        hotkeyManager.shutdown()
        displayLink?.invalidate()
        displayLink = nil
        inputMonitor.shutdown()
        menuBar.shutdown()
        if let obs = reduceMotionObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            reduceMotionObserver = nil
        }
        if let obs = lowPowerObserver {
            NotificationCenter.default.removeObserver(obs)
            lowPowerObserver = nil
        }
    }

    var activeSpriteSelection: SpriteSelection {
        if let customID = preferences.selectedCustomSpriteID,
           let pack = spriteManager.pack(withID: customID) {
            return .custom(pack)
        }
        return .builtIn(preferences.selectedBuiltInSprite)
    }

    func registerPreviewRenderer(_ renderer: PetLayerRenderer, forcedSelection: SpriteSelection? = nil) {
        renderer.setSpriteSelection(forcedSelection ?? activeSpriteSelection)
        previewRenderers[ObjectIdentifier(renderer)] = renderer
        if let forcedSelection {
            previewForcedSelections[ObjectIdentifier(renderer)] = forcedSelection
        }
        if stateMachine.isFullyAsleep {
            renderer.startNativeSleepAnimation(reduceMotion: effectiveReduceMotion)
        } else {
            renderer.render(snapshot: snapshot)
        }
    }

    func unregisterPreviewRenderer(_ renderer: PetLayerRenderer) {
        previewRenderers.removeValue(forKey: ObjectIdentifier(renderer))
        previewForcedSelections.removeValue(forKey: ObjectIdentifier(renderer))
    }

    func triggerTap(isLeft: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        stateMachine.recordKeyEvent(ReducedKeyEvent(timestamp: now, category: isLeft ? .leftHand : .rightHand))
        ensureDisplayLinkRunning()
    }

    func triggerPetted() {
        let now = ProcessInfo.processInfo.systemUptime
        stateMachine.triggerPetted(at: now)
        ensureDisplayLinkRunning()
    }

    func sleepNow() {
        let now = ProcessInfo.processInfo.systemUptime
        stateMachine.forceSleep(at: now)
        ensureDisplayLinkRunning()
    }

    func wakeUp() {
        let now = ProcessInfo.processInfo.systemUptime
        stateMachine.wakeUp(at: now)
        ensureDisplayLinkRunning()
    }

    private func wireCallbacks() {
        inputMonitor.onKeyEvent = { [weak self] event in
            guard let self else { return }
            self.stateMachine.recordKeyEvent(event)
            self.ensureDisplayLinkRunning()
        }

        // Precise counting: only tap-delivered observations reach the counter.
        inputMonitor.onCountingEvent = { [weak self] observation in
            guard let self else { return }
            switch self.keystrokeCounter.ingest(observation) {
            case .counted:
                self.keystrokeDirty = true
                self.menuBar.setKeystrokeCount(self.keystrokeCounter.currentTotalKeystrokes)
            case .countedNewPersonalBest:
                self.keystrokeDirty = true
                self.menuBar.setKeystrokeCount(self.keystrokeCounter.currentTotalKeystrokes)
                self.stateMachine.triggerNewPersonalBest(at: ProcessInfo.processInfo.systemUptime)
            case .ignored:
                break
            }
        }

        inputMonitor.onCounterDelta = { [weak self] delta in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            self.stateMachine.recordPermissionFreeCounterDelta(delta, at: now)
            self.ensureDisplayLinkRunning()
        }

        hotkeyManager.onOpenTew = { [weak self] in
            self?.onOpenSettingsRequested?()
        }

        agentSocket.onPacket = { [weak self] packet in
            self?.handleAgentPacket(packet)
        }

        menuBar.onLeftClick = { [weak self] in
            self?.onTogglePopoverRequested?()
        }
        menuBar.onOpenSettings = { [weak self] in
            self?.onOpenSettingsRequested?()
        }
        menuBar.onPetGesture = { [weak self] in
            self?.triggerPetted()
        }
        menuBar.onSleepNow = { [weak self] in
            self?.sleepNow()
        }
        menuBar.onQuit = {
            NSApp.terminate(nil)
        }
    }

    private func observeSystemSettings() {
        reduceMotionObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.systemReduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                self.applyMotionEnvironment()
            }
        }

        lowPowerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.systemLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
                self.applyMotionEnvironment()
            }
        }

        countingActiveTask = Task { [weak self] in
            guard let self else { return }
            for await active in self.inputMonitor.$isCountingActive.values {
                self.keystrokeCounter.setCountingActive(active)
                self.refreshKeystrokeSnapshot()
            }
        }
    }

    /// Erases all keystroke counts and persists the zeroed state immediately.
    func resetKeystrokeCounter() {
        keystrokeCounter.reset()
        keystrokeDirty = true
        persistKeystrokeStatsIfDirty(force: true)
        menuBar.setKeystrokeCount(keystrokeCounter.currentTotalKeystrokes)
        refreshKeystrokeSnapshot()
    }

    private func syncPreferencesToSubsystems() {
        TewTheme.applyPreset(preferences.themePreset)
        menuBar.setAccentColor(preferences.themePreset == .obsidianCreme ? nil : TewTheme.accentNSColor)
        menuBar.setMonochrome(preferences.monochromeMenuBar)
        menuBar.setShowKeystrokeCount(preferences.showKeystrokeCountInMenuBar)
        menuBar.setKeystrokeCount(keystrokeCounter.currentTotalKeystrokes)
        stateMachine.sleepTimeoutSeconds = preferences.sleepTimeoutSeconds

        let sprite = activeSpriteSelection
        menuBar.setSpriteSelection(sprite)
        for (id, renderer) in previewRenderers {
            renderer.setSpriteSelection(previewForcedSelections[id] ?? sprite)
        }

        if preferences.agentTrackingEnabled {
            agentSocket.start()
        } else {
            agentSocket.stop()
            agentSweepTimer?.invalidate()
            agentSweepTimer = nil
            agentTracker.clearAll(at: Date().timeIntervalSince1970)
            stateMachine.agentState = .idle
            refreshAgentSnapshot()
        }
    }

    func refreshInstalledAgentHooks() {
        var set: Set<AgentProvider> = []
        for p in AgentProvider.allCases {
            if HookConfigMerger.isInstalled(for: p) {
                set.insert(p)
            }
        }
        installedAgentHooks = set
        detectedAgentProviders = HookConfigMerger.detectAvailableProviders()
    }

    func resolvedHookExecutablePath() -> String {
        let installed = TewStorage.installedHookHelperURL()
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/TewHook")
        if FileManager.default.isExecutableFile(atPath: bundled.path) {
            try? FileManager.default.removeItem(at: installed)
            try? FileManager.default.copyItem(at: bundled, to: installed)
            return installed.path
        }
        if FileManager.default.isExecutableFile(atPath: installed.path) {
            return installed.path
        }
        return bundled.path
    }

    func simulateAgentState(_ state: AgentLifecycleState) {
        if !preferences.agentTrackingEnabled {
            preferences.agentTrackingEnabled = true
        }
        let packet = AgentHookPacket(
            provider: .claudeCode,
            state: state,
            sessionKey: "preview-session",
            pid: -1,
            timestamp: Date().timeIntervalSince1970
        )
        handleAgentPacket(packet)
    }

    private func handleAgentPacket(_ packet: AgentHookPacket) {
        guard preferences.agentTrackingEnabled else { return }
        agentTracker.handle(packet)
        refreshAgentSnapshot()
        ensureAgentSweepTimerIfNeeded()
        ensureDisplayLinkRunning()
    }

    func refreshAgentSnapshot() {
        let wallNow = Date().timeIntervalSince1970
        let snap = agentTracker.snapshot(at: wallNow)
        let prevState = lastAgentOverallState
        lastAgentOverallState = snap.overallState
        agentSnapshot = snap
        stateMachine.agentState = preferences.agentTrackingEnabled ? snap.overallState : .idle

        if preferences.agentTrackingEnabled && preferences.agentAlertSoundEnabled && prevState != snap.overallState {
            playAgentAlertSoundIfNeeded(for: snap.overallState)
        }
    }

    private func playAgentAlertSoundIfNeeded(for state: AgentLifecycleState) {
        switch state {
        case .needsYou:
            if let sound = NSSound(named: NSSound.Name("Tink")) {
                sound.volume = 0.35
                sound.play()
            }
        case .done:
            if let sound = NSSound(named: NSSound.Name("Pop")) {
                sound.volume = 0.28
                sound.play()
            }
        case .idle, .working:
            break
        }
    }

    private func ensureAgentSweepTimerIfNeeded() {
        if agentSnapshot.activeSessions.isEmpty {
            agentSweepTimer?.invalidate()
            agentSweepTimer = nil
            return
        }
        guard agentSweepTimer == nil else { return }
        let t = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let wallNow = Date().timeIntervalSince1970
                self.agentTracker.pruneDeadSessions(isPIDAlive: { pid in
                    kill(pid, 0) == 0
                }, now: wallNow)
                self.refreshAgentSnapshot()
                if self.agentSnapshot.activeSessions.isEmpty {
                    self.agentSweepTimer?.invalidate()
                    self.agentSweepTimer = nil
                    TewStorage.saveAgentDailySeconds(self.agentTracker.exportDailySeconds())
                }
            }
        }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        agentSweepTimer = t
    }

    private func applyMotionEnvironment() {
        stateMachine.reduceMotion = effectiveReduceMotion
        updateFrameRateRange()
    }

    private func updateFrameRateRange() {
        guard let link = displayLink else { return }
        if effectiveLowPowerMode || effectiveReduceMotion {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
        } else {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 60, preferred: 60)
        }
    }

    private func ensureDisplayLinkRunning() {
        inputMonitor.setSleeping(false)
        guard displayLink == nil else { return }
        if let link = menuBar.makeDisplayLink(target: self, selector: #selector(onDisplayFrame(_:))) {
            displayLink = link
            updateFrameRateRange()
            link.add(to: .main, forMode: .common)
        }
    }

    private func pauseDisplayLinkForSleep() {
        displayLink?.invalidate()
        displayLink = nil
        inputMonitor.setSleeping(true)
        menuBar.enterNativeSleep(reduceMotion: effectiveReduceMotion)
        for renderer in previewRenderers.values {
            renderer.startNativeSleepAnimation(reduceMotion: effectiveReduceMotion)
        }
    }

    @objc private func onDisplayFrame(_ link: CADisplayLink) {
        let now = ProcessInfo.processInfo.systemUptime
        let snap = stateMachine.step(at: now)
        snapshot = snap
        if uiPetState != snap.state {
            uiPetState = snap.state
        }
        let roundedKPM = Int(round(snap.liveKPM))
        if uiLiveKPM != roundedKPM {
            uiLiveKPM = roundedKPM
        }

        menuBar.render(snapshot: snap)
        for renderer in previewRenderers.values {
            renderer.render(snapshot: snap)
        }

        frameCounter += 1
        if isPopoverOpen && frameCounter % 4 == 0 {
            refreshRhythmBars(at: now)
        }
        if frameCounter % 30 == 0 {
            if isPopoverOpen {
                refreshKeystrokeSnapshot()
                if preferences.agentTrackingEnabled {
                    refreshAgentSnapshot()
                }
            }
            persistKeystrokeStatsIfDirty(force: false)
        }

        if stateMachine.isFullyAsleep {
            persistKeystrokeStatsIfDirty(force: true)
            pauseDisplayLinkForSleep()
        }
    }

    private func refreshRhythmBars(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        let bars = stateMachine.activityTracker.rhythmBars(count: 20, window: 10.0, at: now)
        if bars != rhythmBars {
            rhythmBars = bars
        }
    }

    func refreshKeystrokeSnapshot() {
        let wallNow = Date().timeIntervalSince1970
        keystrokeSnapshot = keystrokeCounter.snapshot(at: wallNow)
    }

    private func persistKeystrokeStatsIfDirty(force: Bool) {
        guard !isEphemeral, keystrokeDirty else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard force || (now - lastKeystrokePersistTime >= 15.0) else { return }
        keystrokeDirty = false
        lastKeystrokePersistTime = now
        TewStorage.saveKeystrokeStats(keystrokeCounter.exportPersisted())
    }
}

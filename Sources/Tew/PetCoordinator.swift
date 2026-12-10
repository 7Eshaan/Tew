import AppKit
import Darwin
import Foundation
import QuartzCore
import TewCore

@MainActor
final class PetCoordinator: NSObject, ObservableObject {
    let inputMonitor = InputMonitorService()
    let menuBar = MenuBarPetController()
    let stateMachine: PetStateMachine
    let statsEngine: TypingStatsEngine
    let soundEngine = SoundEngine()
    let micMonitor = MicActivityMonitor()
    let hotkeyManager = GlobalHotkeyManager()
    let spriteManager = SpritePackManager()
    let agentSocket = AgentSocketServer()
    let agentTracker: AgentSessionTracker
    let loginService = LaunchAtLoginService()
    let updateChecker = UpdateChecker()

    @Published var snapshot: PetRenderSnapshot
    @Published var statsSnapshot: TypingStatsSnapshot
    @Published var agentSnapshot: AgentActivitySnapshot
    @Published var installedAgentHooks: Set<AgentProvider> = []
    @Published var selectedSparklineWindow: TimeWindow = .oneHour {
        didSet { refreshStatsSnapshot() }
    }
    @Published var preferences: TewPreferences {
        didSet {
            TewStorage.savePreferences(preferences)
            syncPreferencesToSubsystems()
        }
    }
    @Published var isPopoverOpen: Bool = false {
        didSet {
            if isPopoverOpen { refreshStatsSnapshot() }
        }
    }
    /// Dynamic Island expanded/collapsed state. Published on the coordinator
    /// (not a plain delegate var) so SwiftUI invalidates reliably even while
    /// the display link is paused during pet sleep.
    @Published var islandExpanded: Bool = false
    @Published var useManualSlider: Bool = false {
        didSet {
            stateMachine.manualSliderWPM = useManualSlider ? manualWPM : nil
            if useManualSlider { ensureDisplayLinkRunning() }
        }
    }
    @Published var manualWPM: Double = 48.0 {
        didSet {
            if useManualSlider {
                stateMachine.manualSliderWPM = manualWPM
                ensureDisplayLinkRunning()
            }
        }
    }
    @Published var sleepTimeoutSeconds: TimeInterval = 120.0 {
        didSet {
            stateMachine.sleepTimeoutSeconds = sleepTimeoutSeconds
            if preferences.sleepTimeoutSeconds != sleepTimeoutSeconds {
                preferences.sleepTimeoutSeconds = sleepTimeoutSeconds
            }
        }
    }
    @Published var tuning: MotionTuning = .default {
        didSet { stateMachine.tuning = tuning }
    }

    @Published var systemReduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    @Published var systemLowPowerMode: Bool = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published var overrideReduceMotion: Bool? = nil {
        didSet { applyMotionEnvironment() }
    }
    @Published var overrideLowPowerMode: Bool? = nil {
        didSet { applyMotionEnvironment() }
    }

    @Published private(set) var liveCPUPercent: Double = 0.0
    @Published private(set) var liveMemoryMB: Double = 0.0
    @Published private(set) var displayLinkActive: Bool = false

    private var displayLink: CADisplayLink?
    private var previewRenderers: [ObjectIdentifier: PetLayerRenderer] = [:]
    private var previewForcedSelections: [ObjectIdentifier: SpriteSelection] = [:]
    private var reduceMotionObserver: NSObjectProtocol?
    private var lowPowerObserver: NSObjectProtocol?
    private var micObserverTask: Task<Void, Never>?

    private var lastCpuNs: UInt64 = 0
    private var lastWallNs: UInt64 = 0
    private var metricsCounter: Int = 0
    private var statsDirty: Bool = false
    private var lastStatsPersistTime: TimeInterval = 0
    private var agentSweepTimer: Timer?

    var effectiveReduceMotion: Bool {
        overrideReduceMotion ?? systemReduceMotion
    }

    var effectiveLowPowerMode: Bool {
        overrideLowPowerMode ?? systemLowPowerMode
    }

    var onTogglePopoverRequested: (() -> Void)?
    var onOpenPreviewRequested: (() -> Void)?
    var onOpenSharePreviewRequested: (() -> Void)?

    override init() {
        let now = ProcessInfo.processInfo.systemUptime
        let wallNow = Date().timeIntervalSince1970
        let prefs = TewStorage.loadPreferences()
        let persistedStats = TewStorage.loadStats()
        let persistedAgent = TewStorage.loadAgentDailySeconds()
        let engine = TypingStatsEngine(persisted: persistedStats)
        let aTracker = AgentSessionTracker(persistedDailySeconds: persistedAgent)
        let sm = PetStateMachine(now: now, sleepTimeoutSeconds: prefs.sleepTimeoutSeconds)

        self.preferences = prefs
        self.sleepTimeoutSeconds = prefs.sleepTimeoutSeconds
        self.statsEngine = engine
        self.agentTracker = aTracker
        self.stateMachine = sm
        let initialSnap = sm.step(at: now)
        self.snapshot = initialSnap
        self.statsSnapshot = engine.snapshot(now: wallNow, liveSmoothedWPM: initialSnap.liveWPM)
        self.agentSnapshot = aTracker.snapshot(at: wallNow)
        super.init()

        refreshInstalledAgentHooks()
        syncPreferencesToSubsystems()
        applyMotionEnvironment()
        wireCallbacks()
        observeSystemSettings()
        ensureDisplayLinkRunning()
    }

    func shutdown() {
        persistStatsIfDirty(force: true)
        TewStorage.saveAgentDailySeconds(agentTracker.exportDailySeconds())
        agentSweepTimer?.invalidate()
        agentSweepTimer = nil
        agentSocket.stop()
        micObserverTask?.cancel()
        hotkeyManager.shutdown()
        micMonitor.shutdown()
        soundEngine.shutdown()
        displayLink?.invalidate()
        displayLink = nil
        displayLinkActive = false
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

    func triggerPersonalBest() {
        let now = ProcessInfo.processInfo.systemUptime
        stateMachine.triggerNewPersonalBest(at: now)
        ensureDisplayLinkRunning()
    }

    func sleepNow() {
        useManualSlider = false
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
            self.soundEngine.isSleeping = false
            self.soundEngine.playKeystroke(category: event.category)
            let newBest = self.statsEngine.record(category: event.category, at: Date().timeIntervalSince1970)
            self.statsDirty = true
            if newBest {
                self.stateMachine.triggerNewPersonalBest(at: event.timestamp)
            }
            self.ensureDisplayLinkRunning()
        }

        inputMonitor.onCounterDelta = { [weak self] delta in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            self.stateMachine.recordPermissionFreeCounterDelta(delta, at: now)
            self.soundEngine.isSleeping = false
            self.soundEngine.playKeystroke(category: .leftHand)
            self.ensureDisplayLinkRunning()
        }

        hotkeyManager.onMuteToggle = { [weak self] in
            guard let self else { return }
            self.preferences.typingSoundsEnabled.toggle()
        }
        hotkeyManager.onOpenTew = { [weak self] in
            self?.onOpenPreviewRequested?()
        }

        agentSocket.onPacket = { [weak self] packet in
            self?.handleAgentPacket(packet)
        }

        menuBar.onLeftClick = { [weak self] in
            self?.onTogglePopoverRequested?()
        }
        menuBar.onOpenPreview = { [weak self] in
            self?.onOpenPreviewRequested?()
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

        micObserverTask = Task { [weak self] in
            guard let self else { return }
            for await micInUse in self.micMonitor.$isMicrophoneInUse.values {
                self.syncPreferencesToSubsystems(micInUse: micInUse)
            }
        }
    }

    private func syncPreferencesToSubsystems(micInUse: Bool? = nil) {
        menuBar.setShowWPMInMenuBar(preferences.showWPMInMenuBar)
        stateMachine.sleepTimeoutSeconds = preferences.sleepTimeoutSeconds
        if sleepTimeoutSeconds != preferences.sleepTimeoutSeconds {
            sleepTimeoutSeconds = preferences.sleepTimeoutSeconds
        }

        let sprite = activeSpriteSelection
        menuBar.setSpriteSelection(sprite)
        for (id, renderer) in previewRenderers {
            renderer.setSpriteSelection(previewForcedSelections[id] ?? sprite)
        }

        soundEngine.selectedPack = preferences.selectedSoundPack
        soundEngine.volume = preferences.soundVolume
        soundEngine.pitchVariationEnabled = preferences.pitchVariationEnabled
        let activeMic = micInUse ?? micMonitor.isMicrophoneInUse
        soundEngine.isMutedByMic = preferences.autoMuteWhenMicInUse && activeMic
        soundEngine.isEnabled = preferences.typingSoundsEnabled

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
        agentSnapshot = snap
        stateMachine.agentState = preferences.agentTrackingEnabled ? snap.overallState : .idle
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
        stateMachine.lowPowerMode = effectiveLowPowerMode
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
        soundEngine.isSleeping = false
        guard displayLink == nil else { return }
        if let link = menuBar.makeDisplayLink(target: self, selector: #selector(onDisplayFrame(_:))) {
            displayLink = link
            updateFrameRateRange()
            link.add(to: .main, forMode: .common)
            displayLinkActive = true
        }
    }

    private func pauseDisplayLinkForSleep() {
        displayLink?.invalidate()
        displayLink = nil
        displayLinkActive = false
        inputMonitor.setSleeping(true)
        soundEngine.isSleeping = true
        menuBar.enterNativeSleep(reduceMotion: effectiveReduceMotion)
        for renderer in previewRenderers.values {
            renderer.startNativeSleepAnimation(reduceMotion: effectiveReduceMotion)
        }
    }

    @objc private func onDisplayFrame(_ link: CADisplayLink) {
        let now = ProcessInfo.processInfo.systemUptime
        let snap = stateMachine.step(at: now)
        snapshot = snap

        menuBar.render(snapshot: snap)
        for renderer in previewRenderers.values {
            renderer.render(snapshot: snap)
        }

        metricsCounter += 1
        if metricsCounter % 30 == 0 {
            sampleSelfProcessMetrics()
            if isPopoverOpen {
                refreshStatsSnapshot()
                if preferences.agentTrackingEnabled {
                    refreshAgentSnapshot()
                }
            }
            persistStatsIfDirty(force: false)
        }

        if stateMachine.isFullyAsleep {
            persistStatsIfDirty(force: true)
            pauseDisplayLinkForSleep()
        }
    }

    func refreshStatsSnapshot() {
        let wallNow = Date().timeIntervalSince1970
        statsSnapshot = statsEngine.snapshot(
            now: wallNow,
            liveSmoothedWPM: snapshot.liveWPM,
            selectedSparklineWindow: selectedSparklineWindow
        )
    }

    private func persistStatsIfDirty(force: Bool) {
        guard statsDirty else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard force || (now - lastStatsPersistTime >= 15.0) else { return }
        statsDirty = false
        lastStatsPersistTime = now
        TewStorage.saveStats(statsEngine.exportPersisted())
    }

    private func sampleSelfProcessMetrics() {
        let nowWall = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        var rusage = rusage_info_v4()
        let rc = withUnsafeMutablePointer(to: &rusage) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rusagePtr in
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, rusagePtr)
            }
        }
        let cpuNs: UInt64 = (rc == 0) ? (rusage.ri_user_time + rusage.ri_system_time) : 0
        if lastWallNs > 0 && nowWall > lastWallNs && cpuNs >= lastCpuNs {
            liveCPUPercent = (Double(cpuNs - lastCpuNs) / Double(nowWall - lastWallNs)) * 100.0
        }
        lastWallNs = nowWall
        lastCpuNs = cpuNs

        var vmInfo = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<natural_t>.stride)
        let kr = withUnsafeMutablePointer(to: &vmInfo) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        if kr == KERN_SUCCESS {
            liveMemoryMB = Double(vmInfo.phys_footprint) / (1024.0 * 1024.0)
        }
    }
}

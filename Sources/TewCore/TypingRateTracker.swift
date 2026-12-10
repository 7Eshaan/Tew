import Foundation

/// Tracks a continuous, smoothly filtered live typing rate and burst personal bests.
public struct TypingRateTracker: Sendable {
    public private(set) var smoothedCPS: Double = 0.0
    public private(set) var lastInputTimestamp: TimeInterval = 0
    public private(set) var bestBurstWPM: Double = 0.0

    /// Window used for instantaneous rate estimation.
    public var rateWindowSeconds: TimeInterval = 2.5
    /// Window used for sustained personal-best burst detection.
    public var burstWindowSeconds: TimeInterval = 5.0

    private var recentEvents: [ReducedKeyEvent] = []
    private var burstEvents: [ReducedKeyEvent] = []
    private var lastPersonalBestTriggerTime: TimeInterval = -100
    private var syntheticPawToggle: Bool = false

    public init(initialBestBurstWPM: Double = 0.0) {
        self.bestBurstWPM = initialBestBurstWPM
    }

    public var smoothedWPM: Double {
        smoothedCPS * 12.0 // (cps * 60) / 5
    }

    /// Records a single categorized key event. Returns `true` if a new personal best burst was achieved.
    @discardableResult
    public mutating func record(_ event: ReducedKeyEvent) -> Bool {
        lastInputTimestamp = event.timestamp
        guard event.category != .shortcut else {
            return false
        }

        recentEvents.append(event)
        burstEvents.append(event)
        prune(at: event.timestamp)

        return evaluatePersonalBest(at: event.timestamp)
    }

    /// Records a delta observed from `CGEventSource.counterForEventType` when Input Monitoring is off.
    /// Returns the synthesized paw categories so the pet alternates paws naturally.
    public mutating func recordCounterDelta(_ delta: UInt32, at timestamp: TimeInterval) -> [KeyCategory] {
        guard delta > 0 else { return [] }
        let clamped = min(Int(delta), 12)
        var categories: [KeyCategory] = []
        categories.reserveCapacity(clamped)

        for i in 0..<clamped {
            syntheticPawToggle.toggle()
            let cat: KeyCategory = syntheticPawToggle ? .leftHand : .rightHand
            let spread = Double(clamped - 1 - i) * 0.025
            let ev = ReducedKeyEvent(timestamp: timestamp - spread, category: cat)
            recentEvents.append(ev)
            burstEvents.append(ev)
            categories.append(cat)
        }
        lastInputTimestamp = timestamp
        prune(at: timestamp)
        return categories
    }

    /// Advances the exponential rate smoother for frame time `dt` at `timestamp`.
    public mutating func step(dt: TimeInterval, at timestamp: TimeInterval) {
        prune(at: timestamp)

        let rawCPS: Double
        if recentEvents.isEmpty {
            rawCPS = 0.0
        } else {
            // Effective span avoids huge spikes on the first 1-2 keystrokes
            let oldest = recentEvents.first?.timestamp ?? timestamp
            let span = max(0.65, min(rateWindowSeconds, timestamp - oldest + 0.25))
            let netCount = netCharacterCount(in: recentEvents)
            rawCPS = Double(netCount) / span
        }

        // Smooth asymmetric filter: snappy attack, gentle release
        let tau = rawCPS > smoothedCPS ? 0.16 : 0.48
        let alpha = 1.0 - exp(-max(0.0, dt) / tau)
        smoothedCPS += (rawCPS - smoothedCPS) * alpha
        if smoothedCPS < 0.02 && rawCPS == 0.0 {
            smoothedCPS = 0.0
        }
    }

    public mutating func reset(at timestamp: TimeInterval = 0) {
        recentEvents.removeAll(keepingCapacity: true)
        burstEvents.removeAll(keepingCapacity: true)
        smoothedCPS = 0.0
        lastInputTimestamp = timestamp
    }

    private mutating func prune(at timestamp: TimeInterval) {
        let rateCutoff = timestamp - rateWindowSeconds
        if let idx = recentEvents.firstIndex(where: { $0.timestamp >= rateCutoff }) {
            if idx > 0 { recentEvents.removeFirst(idx) }
        } else {
            recentEvents.removeAll(keepingCapacity: true)
        }

        let burstCutoff = timestamp - burstWindowSeconds
        if let idx = burstEvents.firstIndex(where: { $0.timestamp >= burstCutoff }) {
            if idx > 0 { burstEvents.removeFirst(idx) }
        } else {
            burstEvents.removeAll(keepingCapacity: true)
        }
    }

    private func netCharacterCount(in events: [ReducedKeyEvent]) -> Int {
        var count = 0
        for ev in events {
            switch ev.category {
            case .leftHand, .rightHand:
                count += 1
            case .delete:
                count = max(0, count - 1)
            case .shortcut:
                break
            }
        }
        return count
    }

    private mutating func evaluatePersonalBest(at timestamp: TimeInterval) -> Bool {
        let net = netCharacterCount(in: burstEvents)
        // Require a meaningful burst (>= 20 net chars in 5s window, >= 35 WPM) and cooldown
        guard net >= 20,
              let first = burstEvents.first?.timestamp,
              timestamp - first >= 2.0 else {
            return false
        }
        let burstWPM = (Double(net) / 5.0) / (burstWindowSeconds / 60.0)
        guard burstWPM >= 35.0, burstWPM > bestBurstWPM + 2.0 else {
            return false
        }
        bestBurstWPM = burstWPM
        if timestamp - lastPersonalBestTriggerTime >= 15.0 {
            lastPersonalBestTriggerTime = timestamp
            return true
        }
        return false
    }
}

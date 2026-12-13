import Foundation

/// Tracks the pet's live typing *activity* — a smoothed measure of how fast
/// keystrokes are arriving right now, used only to drive animation intensity
/// (paw taps, squash, frenzy). This is not a statistic: it persists nothing
/// and converts nothing. Precise counting lives in `KeystrokeCounter`.
public struct TypingActivityTracker: Sendable {
    public private(set) var smoothedKeysPerSecond: Double = 0.0
    public private(set) var lastInputTimestamp: TimeInterval = 0

    /// Window used for instantaneous rate estimation.
    public var rateWindowSeconds: TimeInterval = 2.5
    /// In-memory horizon used exclusively for the live rhythm visualizer (never persisted).
    public var rhythmWindowSeconds: TimeInterval = 12.0

    private var recentEvents: [ReducedKeyEvent] = []
    private var rhythmTimestamps: [TimeInterval] = []
    private var syntheticPawToggle: Bool = false

    public init() {}

    /// Exact measured rate: smoothed keys per second × 60. No word conversion.
    public var smoothedKPM: Double {
        smoothedKeysPerSecond * 60.0
    }

    /// Records a categorized key event for animation purposes.
    /// Shortcuts are excluded from the activity rate (the pet still taps on them);
    /// precise counting of those key-downs happens in `KeystrokeCounter`.
    public mutating func record(_ event: ReducedKeyEvent) {
        lastInputTimestamp = event.timestamp
        guard event.category != .shortcut else { return }

        recentEvents.append(event)
        rhythmTimestamps.append(event.timestamp)
        prune(at: event.timestamp)
    }

    /// Records a delta observed from `CGEventSource.counterForEventType` when
    /// Input Monitoring is off. This feeds pet animation only — the delta is
    /// never presented as a keystroke count.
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
            let ts = timestamp - spread
            let ev = ReducedKeyEvent(timestamp: ts, category: cat)
            recentEvents.append(ev)
            rhythmTimestamps.append(ts)
            categories.append(cat)
        }
        lastInputTimestamp = timestamp
        prune(at: timestamp)
        return categories
    }

    /// Returns `count` normalized bar heights (`0.0 ... 1.0`, oldest → newest)
    /// representing typing cadence across the trailing `window` seconds.
    /// Purely in-memory for the UI rhythm visualizer.
    public func rhythmBars(count: Int, window: TimeInterval? = nil, at timestamp: TimeInterval) -> [Double] {
        guard count > 0 else { return [] }
        let span = min(rhythmWindowSeconds, max(0.5, window ?? rhythmWindowSeconds))
        let start = timestamp - span
        let bucketWidth = span / Double(count)
        // Reference full-height density (~10 keys/sec = frenzy)
        let fullBucketCount = max(1.5, bucketWidth * 9.5)

        var counts = [Double](repeating: 0, count: count)
        for ts in rhythmTimestamps {
            let offset = ts - start
            guard offset >= 0 && offset <= span else { continue }
            let idx = min(count - 1, max(0, Int(offset / bucketWidth)))
            counts[idx] += 1.0
        }

        return counts.map { c in
            guard c > 0 else { return 0.0 }
            return min(1.0, pow(c / fullBucketCount, 0.72))
        }
    }

    /// Advances the exponential rate smoother for frame time `dt` at `timestamp`.
    public mutating func step(dt: TimeInterval, at timestamp: TimeInterval) {
        prune(at: timestamp)

        let rawKPS: Double
        if recentEvents.isEmpty {
            rawKPS = 0.0
        } else {
            // Effective span avoids huge spikes on the first 1-2 keystrokes
            let oldest = recentEvents.first?.timestamp ?? timestamp
            let span = max(0.65, min(rateWindowSeconds, timestamp - oldest + 0.25))
            rawKPS = Double(recentEvents.count) / span
        }

        // Smooth asymmetric filter: snappy attack, gentle release
        let tau = rawKPS > smoothedKeysPerSecond ? 0.16 : 0.48
        let alpha = 1.0 - exp(-max(0.0, dt) / tau)
        smoothedKeysPerSecond += (rawKPS - smoothedKeysPerSecond) * alpha
        if smoothedKeysPerSecond < 0.02 && rawKPS == 0.0 {
            smoothedKeysPerSecond = 0.0
        }
    }

    public mutating func reset(at timestamp: TimeInterval = 0) {
        recentEvents.removeAll(keepingCapacity: true)
        rhythmTimestamps.removeAll(keepingCapacity: true)
        smoothedKeysPerSecond = 0.0
        lastInputTimestamp = timestamp
    }

    private mutating func prune(at timestamp: TimeInterval) {
        let rateCutoff = timestamp - rateWindowSeconds
        if let idx = recentEvents.firstIndex(where: { $0.timestamp >= rateCutoff }) {
            if idx > 0 { recentEvents.removeFirst(idx) }
        } else {
            recentEvents.removeAll(keepingCapacity: true)
        }

        let rhythmCutoff = timestamp - rhythmWindowSeconds
        if let idx = rhythmTimestamps.firstIndex(where: { $0 >= rhythmCutoff }) {
            if idx > 0 { rhythmTimestamps.removeFirst(idx) }
        } else {
            rhythmTimestamps.removeAll(keepingCapacity: true)
        }
    }
}

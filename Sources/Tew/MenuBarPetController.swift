import AppKit
import QuartzCore
import TewCore

/// Manages the NSStatusItem and attaches the Core Animation pet layer directly to NSStatusBarButton.
@MainActor
final class MenuBarPetController: NSResponder {
    let statusItem: NSStatusItem
    let renderer: PetLayerRenderer

    var onLeftClick: (() -> Void)?
    var onPetGesture: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onSleepNow: (() -> Void)?
    var onQuit: (() -> Void)?

    private var appearanceObservation: NSKeyValueObservation?

    // Optional all-time keystroke count shown beside the pet.
    // Same styling as the capsule KPM (rounded bold), scaled for the menu bar.
    private let keystrokeTextLayer = CATextLayer()
    private let keystrokeFont: NSFont = {
        let base = NSFont.systemFont(ofSize: 13, weight: .bold)
        if let rounded = base.fontDescriptor.withDesign(.rounded) {
            return NSFont(descriptor: rounded, size: 13) ?? base
        }
        return base
    }()
    private var showKeystrokeCount: Bool = false
    private var lastKeystrokeText: String = "0"
    /// User's custom UI accent (nil = default crème styling).
    private var customAccentColor: NSColor?
    private var isMonochrome: Bool = false

    // Optional per-provider circular 5h usage rings pinned in the menu bar.
    private struct UsageRingNode {
        let container: CALayer
        let trackLayer: CAShapeLayer
        let progressLayer: CAShapeLayer
        let logoLayer: CALayer
    }

    private let usageRingsContainer = CALayer()
    private var usageRingNodes: [AgentProvider: UsageRingNode] = [:]
    private var pinnedUsageProviders: [AgentProvider] = []
    private var usageSnapshotsByProvider: [AgentProvider: AgentUsageSnapshot] = [:]

    private let ringDiameter: CGFloat = 18
    private let ringSpacing: CGFloat = 4
    private let ringLineWidth: CGFloat = 2.0

    private var trackingArea: NSTrackingArea?
    private var hoverStrokeCount: Int = 0
    private var lastHoverTime: TimeInterval = 0
    private var lastHoverX: CGFloat = 0

    override init() {
        let item = NSStatusBar.system.statusItem(withLength: 50)
        self.statusItem = item
        let scale = item.button?.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        // Larger canvas + flipped geometry: the status button's layer
        // renders unflipped contents upside-down relative to NSView hosts.
        self.renderer = PetLayerRenderer(size: CGSize(width: 50, height: 26), scale: scale, style: .menuBarAdaptive, flipped: true)
        super.init()

        configureButton()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func shutdown() {
        appearanceObservation?.invalidate()
        appearanceObservation = nil
        if let button = statusItem.button, let area = trackingArea {
            button.removeTrackingArea(area)
            trackingArea = nil
        }
    }

    func render(snapshot: PetRenderSnapshot) {
        renderer.render(snapshot: snapshot)
    }

    func setSpriteSelection(_ selection: SpriteSelection) {
        renderer.setSpriteSelection(selection)
    }

    func setMonochrome(_ enabled: Bool) {
        isMonochrome = enabled
        renderer.setMonochrome(enabled)
        if let appearance = statusItem.button?.effectiveAppearance {
            updateUsageRingsAppearanceAndProgress(for: appearance)
        }
    }

    func setShowKeystrokeCount(_ enabled: Bool) {
        guard showKeystrokeCount != enabled else { return }
        showKeystrokeCount = enabled
        relayoutStatusItem()
    }

    func setKeystrokeCount(_ total: Int64) {
        let text = total.formatted()
        guard text != lastKeystrokeText else { return }
        lastKeystrokeText = text
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        keystrokeTextLayer.string = text
        keystrokeTextLayer.frame.size.width = textWidth(text) + 4
        CATransaction.commit()
        if showKeystrokeCount {
            relayoutStatusItem()
        }
    }

    func setPinnedUsageProviders(_ providers: Set<AgentProvider>) {
        let ordered = AgentProvider.allCases.filter { providers.contains($0) }
        guard ordered != pinnedUsageProviders else { return }
        pinnedUsageProviders = ordered
        rebuildUsageRingLayers()
        relayoutStatusItem()
        if let appearance = statusItem.button?.effectiveAppearance {
            updateUsageRingsAppearanceAndProgress(for: appearance)
        }
        updateTooltip()
    }

    func setUsageSnapshots(_ snapshots: [AgentUsageSnapshot]) {
        var map: [AgentProvider: AgentUsageSnapshot] = [:]
        for snap in snapshots {
            map[snap.provider] = snap
        }
        usageSnapshotsByProvider = map
        if !pinnedUsageProviders.isEmpty, let appearance = statusItem.button?.effectiveAppearance {
            updateUsageRingsAppearanceAndProgress(for: appearance)
        }
        updateTooltip()
    }

    private func textWidth(_ text: String) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: keystrokeFont]).width)
    }

    private func relayoutStatusItem() {
        let countWidth = textWidth(lastKeystrokeText)
        let ringsCount = pinnedUsageProviders.count

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        keystrokeTextLayer.isHidden = !showKeystrokeCount
        keystrokeTextLayer.frame = CGRect(x: 54, y: 5, width: countWidth + 4, height: 16)

        if ringsCount > 0 {
            let ringsStartX: CGFloat = showKeystrokeCount ? (54 + countWidth + 7) : 52
            let ringsTotalWidth = CGFloat(ringsCount) * ringDiameter + CGFloat(max(0, ringsCount - 1)) * ringSpacing
            usageRingsContainer.isHidden = false
            usageRingsContainer.frame = CGRect(x: ringsStartX, y: 0, width: ringsTotalWidth, height: 26)
            for (index, provider) in pinnedUsageProviders.enumerated() {
                if let node = usageRingNodes[provider] {
                    let x = CGFloat(index) * (ringDiameter + ringSpacing)
                    node.container.frame = CGRect(x: x, y: 4, width: ringDiameter, height: ringDiameter)
                }
            }
            CATransaction.commit()
            statusItem.length = ringsStartX + ringsTotalWidth + 6
        } else {
            usageRingsContainer.isHidden = true
            CATransaction.commit()
            statusItem.length = showKeystrokeCount ? (54 + countWidth + 10) : 50
        }
    }

    private func rebuildUsageRingLayers() {
        let scale = statusItem.button?.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for node in usageRingNodes.values {
            node.container.removeFromSuperlayer()
        }
        usageRingNodes.removeAll()

        let center = CGPoint(x: ringDiameter * 0.5, y: ringDiameter * 0.5)
        let radius = (ringDiameter - ringLineWidth) * 0.5 - 0.3
        let ringPath = CGMutablePath()
        // Inside `usageRingsContainer` (`isGeometryFlipped = true`, matching `renderer.rootLayer`),
        // local coordinates are standard Y-up: +pi/2 is 12 o'clock and `clockwise: true` sweeps clockwise.
        ringPath.addArc(
            center: center,
            radius: radius,
            startAngle: .pi / 2,
            endAngle: .pi / 2 - 2 * .pi,
            clockwise: true
        )

        let logoSize: CGFloat = 9.5
        let logoOrigin = (ringDiameter - logoSize) * 0.5

        for provider in pinnedUsageProviders {
            let container = CALayer()
            container.bounds = CGRect(x: 0, y: 0, width: ringDiameter, height: ringDiameter)
            container.contentsScale = scale

            let track = CAShapeLayer()
            track.frame = container.bounds
            track.path = ringPath
            track.fillColor = nil
            track.lineWidth = ringLineWidth
            track.lineCap = .round
            track.contentsScale = scale

            let progress = CAShapeLayer()
            progress.frame = container.bounds
            progress.path = ringPath
            progress.fillColor = nil
            progress.lineWidth = ringLineWidth
            progress.lineCap = .round
            progress.strokeStart = 0
            progress.strokeEnd = 0
            progress.contentsScale = scale

            let logo = CALayer()
            logo.frame = CGRect(x: logoOrigin, y: logoOrigin, width: logoSize, height: logoSize)
            logo.contentsGravity = .resizeAspect
            logo.contentsScale = scale

            container.addSublayer(track)
            container.addSublayer(progress)
            container.addSublayer(logo)
            usageRingsContainer.addSublayer(container)

            usageRingNodes[provider] = UsageRingNode(
                container: container,
                trackLayer: track,
                progressLayer: progress,
                logoLayer: logo
            )
        }

        CATransaction.commit()
    }

    private func updateUsageRingsAppearanceAndProgress(for appearance: NSAppearance) {
        guard !pinnedUsageProviders.isEmpty else { return }
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let now = Date().timeIntervalSince1970

        let monoFg = isDark
            ? NSColor(white: 1.0, alpha: 0.92)
            : NSColor(white: 0.08, alpha: 0.86)
        let criticalColor = isDark
            ? NSColor(srgbRed: 1.00, green: 0.36, blue: 0.42, alpha: 0.98)
            : NSColor(srgbRed: 0.88, green: 0.16, blue: 0.24, alpha: 0.95)

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for provider in pinnedUsageProviders {
            guard let node = usageRingNodes[provider] else { continue }
            let snapshot = usageSnapshotsByProvider[provider]
            let percent = snapshot?.primaryPercent(at: now) ?? 0
            let hasReading = snapshot != nil
            let isCritical = hasReading && percent >= 90

            if isMonochrome {
                node.trackLayer.strokeColor = monoFg.withAlphaComponent(hasReading ? 0.22 : 0.26).cgColor
                node.progressLayer.strokeColor = (isCritical ? criticalColor : monoFg).cgColor
                node.logoLayer.contents = ProviderLogoStore.cgImage(for: provider, monochromeTint: monoFg)
            } else {
                let brand = TewTheme.providerNSColor(for: provider)
                let strokeBrand = isDark
                    ? brand.withAlphaComponent(0.98)
                    : (brand.blended(withFraction: 0.22, of: .black)?.withAlphaComponent(0.95) ?? brand)
                node.trackLayer.strokeColor = brand.withAlphaComponent(isDark ? 0.24 : 0.26).cgColor
                node.progressLayer.strokeColor = (isCritical ? criticalColor : strokeBrand).cgColor
                node.logoLayer.contents = ProviderLogoStore.cgImage(for: provider, monochromeTint: nil)
            }

            if hasReading {
                node.trackLayer.lineDashPattern = nil
                let fraction = CGFloat(min(100.0, max(0.0, percent)) / 100.0)
                node.progressLayer.strokeEnd = percent > 0 ? max(0.04, fraction) : 0
                node.logoLayer.opacity = 1.0
            } else {
                node.trackLayer.lineDashPattern = [2.4, 2.4]
                node.progressLayer.strokeEnd = 0
                node.logoLayer.opacity = 0.58
            }
        }

        CATransaction.commit()
    }

    private func updateTooltip() {
        guard let button = statusItem.button else { return }
        guard !pinnedUsageProviders.isEmpty else {
            button.toolTip = "Tew — Click to preview, hover & rub to pet"
            return
        }
        let now = Date().timeIntervalSince1970
        let parts: [String] = pinnedUsageProviders.map { provider in
            let name = shortProviderName(provider)
            guard let snap = usageSnapshotsByProvider[provider] else {
                return "\(name) —"
            }
            let five = snap.fiveHour.map { "\(Int(round($0.effectiveUsedPercent(at: now))))%" }
            let week = snap.weekly.map { "Wk \(Int(round($0.effectiveUsedPercent(at: now))))%" }
            switch (five, week) {
            case let (f?, w?): return "\(name) \(f) (\(w))"
            case let (f?, nil): return "\(name) \(f)"
            case let (nil, w?): return "\(name) \(w)"
            case (nil, nil): return "\(name) —"
            }
        }
        button.toolTip = "Tew · " + parts.joined(separator: " · ")
    }

    private func shortProviderName(_ provider: AgentProvider) -> String {
        switch provider {
        case .claudeCode: "Claude"
        case .codex: "Codex"
        case .cursor: "Cursor"
        case .antigravity: "AGY"
        case .opencode: "OpenCode"
        }
    }

    func enterNativeSleep(reduceMotion: Bool) {
        renderer.startNativeSleepAnimation(reduceMotion: reduceMotion)
    }

    func makeDisplayLink(target: Any, selector: Selector) -> CADisplayLink? {
        statusItem.button?.displayLink(target: target, selector: selector)
    }

    /// Detects if the menu bar item is turned off in System Settings, occluded, or clipped by notch/overflow.
    func detectVisibilityIssue() -> String? {
        if !statusItem.isVisible {
            return "Tew's menu bar icon is disabled in System Settings."
        }
        guard let button = statusItem.button, let win = button.window else {
            return "Tew's menu bar icon has no active menu bar space (overflow or hidden)."
        }
        if !win.occlusionState.contains(.visible) || win.frame.width < 4 {
            return "Tew's menu bar icon is pushed into overflow or hidden behind the notch."
        }
        if let screen = win.screen, let rightArea = screen.auxiliaryTopRightArea {
            if win.frame.minX < rightArea.minX - 2 {
                return "Tew's menu bar icon appears clipped by the MacBook camera notch."
            }
        }
        return nil
    }

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.title = ""
        button.image = nil
        button.toolTip = "Tew — Click to preview, hover & rub to pet"
        button.wantsLayer = true
        button.target = self
        button.action = #selector(handleButtonAction(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        if let hostLayer = button.layer {
            let scale = button.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
            hostLayer.addSublayer(renderer.rootLayer)

            keystrokeTextLayer.contentsScale = scale
            keystrokeTextLayer.font = keystrokeFont
            keystrokeTextLayer.fontSize = 13
            keystrokeTextLayer.alignmentMode = .left
            keystrokeTextLayer.frame = CGRect(x: 54, y: 5, width: textWidth(lastKeystrokeText) + 4, height: 16)
            keystrokeTextLayer.string = lastKeystrokeText
            keystrokeTextLayer.isHidden = true
            hostLayer.addSublayer(keystrokeTextLayer)

            // Match `renderer.rootLayer`'s flipped geometry so logos and clockwise arcs draw upright.
            usageRingsContainer.isGeometryFlipped = true
            usageRingsContainer.contentsScale = scale
            usageRingsContainer.isHidden = true
            hostLayer.addSublayer(usageRingsContainer)
        }

        updateKeystrokeTextColor(for: button.effectiveAppearance)
        renderer.applyAppearance(button.effectiveAppearance)
        updateUsageRingsAppearanceAndProgress(for: button.effectiveAppearance)
        appearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] btn, _ in
            Task { @MainActor [weak self] in
                self?.renderer.applyAppearance(btn.effectiveAppearance)
                self?.updateKeystrokeTextColor(for: btn.effectiveAppearance)
                self?.updateUsageRingsAppearanceAndProgress(for: btn.effectiveAppearance)
            }
        }

        let area = NSTrackingArea(
            rect: button.bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        button.addTrackingArea(area)
        trackingArea = area
    }

    @objc private func handleButtonAction(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || (event?.modifierFlags.contains(.control) == true) {
            showContextMenu(from: sender)
        } else {
            onLeftClick?()
        }
    }

    @objc override func mouseMoved(with event: NSEvent) {
        guard let button = statusItem.button else { return }
        let loc = button.convert(event.locationInWindow, from: nil)
        // Only trigger petting when stroking over the pet itself (not the count or usage rings)
        guard loc.x <= 50 else {
            hoverStrokeCount = 0
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastHoverTime > 0.8 {
            hoverStrokeCount = 0
            lastHoverX = loc.x
        }
        if abs(loc.x - lastHoverX) >= 4.0 {
            hoverStrokeCount += 1
            lastHoverX = loc.x
            lastHoverTime = now
            if hoverStrokeCount >= 2 {
                hoverStrokeCount = 0
                onPetGesture?()
            }
        }
    }

    @objc override func mouseExited(with event: NSEvent) {
        hoverStrokeCount = 0
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings…", action: #selector(menuOpenSettings), keyEquivalent: "")
        menu.addItem(withTitle: "Pet Tew", action: #selector(menuPet), keyEquivalent: "")
        menu.addItem(withTitle: "Sleep Now", action: #selector(menuSleep), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Tew", action: #selector(menuQuit), keyEquivalent: "q")
        for item in menu.items {
            item.target = self
        }
        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuOpenSettings() { onOpenSettings?() }
    @objc private func menuPet() { onPetGesture?() }
    @objc private func menuSleep() { onSleepNow?() }
    @objc private func menuQuit() { onQuit?() }

    /// Applies the user's custom accent to the menu-bar count text
    /// (nil restores the default crème/brown styling).
    func setAccentColor(_ color: NSColor?) {
        customAccentColor = color
        if let appearance = statusItem.button?.effectiveAppearance {
            updateKeystrokeTextColor(for: appearance)
        }
    }

    private func updateKeystrokeTextColor(for appearance: NSAppearance) {
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let foreground: NSColor
        if let accent = customAccentColor {
            // Dark menu bars take the accent as-is; light ones get a
            // darkened version so it stays legible.
            foreground = isDark
                ? accent.withAlphaComponent(0.95)
                : (accent.blended(withFraction: 0.45, of: .black)?.withAlphaComponent(0.9) ?? accent)
        } else {
            foreground = isDark
                ? NSColor(srgbRed: 1.0, green: 0.94, blue: 0.82, alpha: 0.95)
                : NSColor(srgbRed: 0.24, green: 0.16, blue: 0.12, alpha: 0.9)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        keystrokeTextLayer.foregroundColor = foreground.cgColor
        CATransaction.commit()
    }
}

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
    var onOpenPreview: (() -> Void)?
    var onSleepNow: (() -> Void)?
    var onQuit: (() -> Void)?

    private let wpmTextLayer = CATextLayer()
    private var showWPMInMenuBar: Bool = false
    private var lastDisplayedWPMText: String = ""

    private var appearanceObservation: NSKeyValueObservation?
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
        if showWPMInMenuBar {
            let text: String
            if snapshot.liveWPM >= 1.0 {
                text = "\(Int(round(snapshot.liveWPM))) wpm"
            } else {
                text = "— wpm"
            }
            if text != lastDisplayedWPMText {
                lastDisplayedWPMText = text
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                wpmTextLayer.string = text
                CATransaction.commit()
            }
        }
    }

    func setSpriteSelection(_ selection: SpriteSelection) {
        renderer.setSpriteSelection(selection)
    }

    func setShowWPMInMenuBar(_ enabled: Bool) {
        guard showWPMInMenuBar != enabled else { return }
        showWPMInMenuBar = enabled
        statusItem.length = enabled ? 104 : 50
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wpmTextLayer.isHidden = !enabled
        if !enabled {
            lastDisplayedWPMText = ""
        }
        CATransaction.commit()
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
            hostLayer.addSublayer(renderer.rootLayer)
            wpmTextLayer.contentsScale = button.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
            wpmTextLayer.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            wpmTextLayer.fontSize = 11
            wpmTextLayer.alignmentMode = .left
            wpmTextLayer.frame = CGRect(x: 52, y: 5, width: 48, height: 15)
            wpmTextLayer.isHidden = true
            hostLayer.addSublayer(wpmTextLayer)
        }

        updateWPMTextColor(for: button.effectiveAppearance)
        renderer.applyAppearance(button.effectiveAppearance)
        appearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] btn, _ in
            Task { @MainActor [weak self] in
                self?.renderer.applyAppearance(btn.effectiveAppearance)
                self?.updateWPMTextColor(for: btn.effectiveAppearance)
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
        menu.addItem(withTitle: "Animation Preview & Tuning...", action: #selector(menuOpenPreview), keyEquivalent: "")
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

    @objc private func menuOpenPreview() { onOpenPreview?() }
    @objc private func menuPet() { onPetGesture?() }
    @objc private func menuSleep() { onSleepNow?() }
    @objc private func menuQuit() { onQuit?() }

    private func updateWPMTextColor(for appearance: NSAppearance) {
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wpmTextLayer.foregroundColor = isDark
            ? NSColor(srgbRed: 1.0, green: 0.94, blue: 0.82, alpha: 0.95).cgColor
            : NSColor(srgbRed: 0.24, green: 0.16, blue: 0.12, alpha: 0.9).cgColor
        CATransaction.commit()
    }
}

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
    var onOpenIslandSettings: (() -> Void)?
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

    func setShowKeystrokeCount(_ enabled: Bool) {
        guard showKeystrokeCount != enabled else { return }
        showKeystrokeCount = enabled
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        keystrokeTextLayer.isHidden = !enabled
        CATransaction.commit()
        statusItem.length = enabled ? statusLength(for: lastKeystrokeText) : 50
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
            statusItem.length = statusLength(for: text)
        }
    }

    private func textWidth(_ text: String) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: keystrokeFont]).width)
    }

    private func statusLength(for text: String) -> CGFloat {
        // Pet canvas occupies the first 50pt; count starts at x=54 with trailing padding.
        54 + textWidth(text) + 10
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
            keystrokeTextLayer.contentsScale = button.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
            keystrokeTextLayer.font = keystrokeFont
            keystrokeTextLayer.fontSize = 13
            keystrokeTextLayer.alignmentMode = .left
            keystrokeTextLayer.frame = CGRect(x: 54, y: 5, width: textWidth(lastKeystrokeText) + 4, height: 16)
            keystrokeTextLayer.string = lastKeystrokeText
            keystrokeTextLayer.isHidden = true
            hostLayer.addSublayer(keystrokeTextLayer)
        }

        updateKeystrokeTextColor(for: button.effectiveAppearance)
        renderer.applyAppearance(button.effectiveAppearance)
        appearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] btn, _ in
            Task { @MainActor [weak self] in
                self?.renderer.applyAppearance(btn.effectiveAppearance)
                self?.updateKeystrokeTextColor(for: btn.effectiveAppearance)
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
        menu.addItem(withTitle: "Settings…", action: #selector(menuOpenSettings), keyEquivalent: "")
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

    @objc private func menuOpenSettings() { onOpenIslandSettings?() }
    @objc private func menuOpenPreview() { onOpenPreview?() }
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

import AppKit
import SwiftUI
import TewCore

/// Pure Core Animation NSView host for displaying `PetLayerRenderer` inside SwiftUI without continuous SwiftUI redraws.
struct PetLayerCanvasView: NSViewRepresentable {
    let coordinator: PetCoordinator
    let style: PetRenderStyle
    let forcedDarkAppearance: Bool?
    var forcedSelection: SpriteSelection? = nil
    var onTap: (() -> Void)?

    func makeNSView(context: Context) -> PetHostNSView {
        let view = PetHostNSView(coordinator: coordinator, style: style, forcedDarkAppearance: forcedDarkAppearance, forcedSelection: forcedSelection)
        view.onTap = onTap
        return view
    }

    func updateNSView(_ nsView: PetHostNSView, context: Context) {
        nsView.onTap = onTap
        nsView.updateAppearance(forcedDarkAppearance: forcedDarkAppearance)
    }

    final class PetHostNSView: NSView {
        private let coordinator: PetCoordinator
        private let renderer: PetLayerRenderer
        private var forcedDark: Bool?
        var onTap: (() -> Void)?

        init(coordinator: PetCoordinator, style: PetRenderStyle, forcedDarkAppearance: Bool?, forcedSelection: SpriteSelection? = nil) {
            self.coordinator = coordinator
            self.forcedDark = forcedDarkAppearance
            let scale = NSScreen.main?.backingScaleFactor ?? 2.0
            self.renderer = PetLayerRenderer(size: CGSize(width: 120, height: 90), scale: scale, style: style)
            super.init(frame: NSRect(x: 0, y: 0, width: 120, height: 90))
            wantsLayer = true
            layer?.addSublayer(renderer.rootLayer)
            updateAppearance(forcedDarkAppearance: forcedDarkAppearance)
            coordinator.registerPreviewRenderer(renderer, forcedSelection: forcedSelection)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        deinit {
            let r = renderer
            let c = coordinator
            Task { @MainActor in
                c.unregisterPreviewRenderer(r)
            }
        }

        override func layout() {
            super.layout()
            let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
            renderer.updateLayout(size: bounds.size, scale: scale)
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            updateAppearance(forcedDarkAppearance: forcedDark)
        }

        override func mouseDown(with event: NSEvent) {
            onTap?()
        }

        func updateAppearance(forcedDarkAppearance: Bool?) {
            forcedDark = forcedDarkAppearance
            if let dark = forcedDarkAppearance {
                renderer.applyAppearance(NSAppearance(named: dark ? .darkAqua : .aqua) ?? effectiveAppearance)
            } else {
                renderer.applyAppearance(effectiveAppearance)
            }
        }
    }
}


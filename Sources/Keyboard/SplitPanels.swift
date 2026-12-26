// SPDX-License-Identifier: BSD-2-Clause-Patent
import AppKit

/// NSView.hitTest(nil) alone cannot deliver a click to another application.
/// In split mode the full panel only draws. Two independent windows accept
/// touches on the wings. A third contains the continuous shortcut/candidate bar.
/// The uncovered area below it belongs to the application under the keyboard.
@MainActor
final class ErhaiSplitPanels {
    private var wings: [OPDNonActivatingPanel] = []
    private var bar: OPDNonActivatingPanel?
    private weak var parent: NSView?
    private weak var topBar: NSView?
    private weak var viewAboveBar: NSView?

    private func makePanel(frame: CGRect, above owner: NSPanel) -> OPDNonActivatingPanel {
        let p = OPDNonActivatingPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: false)
        p.level = NSWindow.Level(rawValue: owner.level.rawValue + 1)
        p.isOpaque = false
        p.hidesOnDeactivate = false
        p.isFloatingPanel = true
        p.hasShadow = false
        p.collectionBehavior = owner.collectionBehavior
        p.backgroundColor = .black.withAlphaComponent(0.01)
        return p
    }

    func show(owner: NSPanel, view: OPDMultiTouchKeyView, topBar: NSView, barFrame: CGRect) {
        owner.ignoresMouseEvents = true
        let frame = owner.convertToScreen(view.frame)
        for (index, rect) in ErhaiDisplay.wings(in: frame).enumerated() {
            if wings.count == index {
                let p = makePanel(frame: rect, above: owner)
                p.contentView = WingView(frame: CGRect(origin: .zero, size: rect.size), keyboard: view)
                wings.append(p)
            }
            let wing = wings[index]
            wing.setFrame(rect, display: true)
            (wing.contentView as? WingView)?.offsetX = rect.minX - frame.minX
            if !wing.isVisible { wing.orderFrontRegardless() }
        }
        let target = owner.convertToScreen(barFrame)
        if bar == nil {
            parent = topBar.superview
            self.topBar = topBar
            if let peers = parent?.subviews, let index = peers.firstIndex(of: topBar) {
                viewAboveBar = peers.dropFirst(index + 1).first
            }
            let p = makePanel(frame: target, above: owner)
            topBar.removeFromSuperview()
            p.backgroundColor = .clear
            p.contentView = topBar
            bar = p
        }
        bar?.setFrame(target, display: true)
        if bar?.isVisible == false { bar?.orderFrontRegardless() }
    }

    func hide(owner: NSPanel, barFrame: CGRect) {
        wings.forEach { $0.orderOut(nil) }
        bar?.orderOut(nil)
        if let bar, let topBar, let parent {
            bar.contentView = nil
            topBar.frame = barFrame
            parent.addSubview(topBar, positioned: .below, relativeTo: viewAboveBar)
        }
        bar = nil
        owner.ignoresMouseEvents = false
    }

    func contains(_ point: NSPoint) -> Bool {
        if let bar, bar.isVisible && bar.frame.contains(point) { return true }
        return wings.contains { $0.isVisible && $0.frame.contains(point) }
    }
}

@MainActor
private final class WingView: NSView {
    weak var keyboard: OPDMultiTouchKeyView?
    var offsetX: CGFloat = 0
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(frame: CGRect, keyboard: OPDMultiTouchKeyView) {
        self.keyboard = keyboard
        super.init(frame: frame)
        allowedTouchTypes = [.direct]
        addGestureRecognizer(WingGestureRecognizer(wing: self))
        keyboard.installPinch(on: self)
    }
    required init?(coder: NSCoder) { nil }

    private func localPoint(_ event: NSEvent) -> NSPoint {
        let p = convert(event.locationInWindow, from: nil)
        return NSPoint(x: p.x + offsetX, y: p.y)
    }
    override func mouseDown(with event: NSEvent) { keyboard?.pointerDown(at: localPoint(event)) }
    override func mouseDragged(with event: NSEvent) { keyboard?.pointerDragged(to: localPoint(event)) }
    override func mouseUp(with event: NSEvent) { keyboard?.mouseUp(with: event) }
}

@MainActor
private final class WingGestureRecognizer: NSGestureRecognizer {
    weak var wing: WingView?
    init(wing: WingView) {
        self.wing = wing
        super.init(target: nil, action: nil)
        allowedTouchTypes = [.direct]
        delaysPrimaryMouseButtonEvents = false
    }
    required init?(coder: NSCoder) { nil }
    private func forward(_ event: NSEvent, _ phase: NSTouch.Phase) {
        guard let wing else { return }
        let touches = event.touches(matching: phase, in: wing)
        for touch in touches {
            let p = touch.location(in: wing)
            wing.keyboard?.wingTouch(touch, at: CGPoint(x: p.x + wing.offsetX, y: p.y))
        }
        if phase == .cancelled { state = .cancelled }
        else if phase == .ended && event.touches(matching: .touching, in: wing).isEmpty { state = .ended }
        else { state = state == .possible ? .began : .changed }
    }
    override func touchesBegan(with event: NSEvent) { forward(event, .began) }
    override func touchesMoved(with event: NSEvent) { forward(event, .moved) }
    override func touchesEnded(with event: NSEvent) { forward(event, .ended) }
    override func touchesCancelled(with event: NSEvent) { forward(event, .cancelled) }
}

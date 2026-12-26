// SPDX-License-Identifier: BSD-2-Clause-Patent
import AppKit

struct KeyboardSize {
    static let minimum = 60
    struct Limits: Equatable {
        let width: Int
        let height: Int
    }
    static func clamp(_ percent: Int, maximum: Int) -> Int {
        min(maximum, max(minimum, percent))
    }

    let mode: OPDKeyboardPresentationMode
    let portrait: Bool

    var preferenceKey: String {
        "KbdSizePercent.\(mode.rawValue).\(portrait ? "portrait" : "landscape")"
    }

    func load(from preferences: UserDefaults) -> Int {
        preferences.object(forKey: preferenceKey) as? Int ?? 100
    }

    var heightPreferenceKey: String { preferenceKey + ".height" }

    func loadHeight(from preferences: UserDefaults) -> Int {
        preferences.object(forKey: heightPreferenceKey) as? Int ?? load(from: preferences)
    }

    /// Measure against the original screen-space frame throughout a gesture.
    /// Using the new frame on each move feeds rounding errors back into the drag.
    struct Start {
        let frame: CGRect
        let percent: Int
        let heightPercent: Int
        let limits: Limits

        private func scaled(_ percent: Int, by factor: CGFloat, maximum: Int) -> Int {
            guard factor.isFinite else { return percent }
            let value = CGFloat(percent) * factor
            return Int(min(CGFloat(maximum), max(CGFloat(minimum), value)).rounded())
        }

        func scaled(by factor: CGFloat) -> (width: Int, height: Int) {
            guard factor.isFinite else { return (percent, heightPercent) }
            let low = CGFloat(minimum) / CGFloat(min(percent, heightPercent))
            let high = min(CGFloat(limits.width) / CGFloat(percent), CGFloat(limits.height) / CGFloat(heightPercent))
            let bounded = min(high, max(low, factor))
            return (scaled(percent, by: bounded, maximum: limits.width),
                    scaled(heightPercent, by: bounded, maximum: limits.height))
        }

        func dragged(by delta: CGPoint, edge: FloatingResizeEdge?) -> (width: Int, height: Int) {
            guard frame.width > 0, frame.height > 0 else { return (percent, heightPercent) }
            guard let edge else { return (percent, scaled(percent, by: 1 + delta.y / frame.height, maximum: limits.height)) }
            return (scaled(percent, by: 1 + CGFloat(edge.x) * delta.x / frame.width, maximum: limits.width),
                    scaled(heightPercent, by: 1 + CGFloat(edge.y) * delta.y / frame.height, maximum: limits.height))
        }
    }
}

enum FloatingResizeEdge: CaseIterable {
    case topLeft, top, topRight, left, right, bottomLeft, bottom, bottomRight

    var x: Int {
        switch self {
        case .topLeft, .left, .bottomLeft: -1
        case .topRight, .right, .bottomRight: 1
        default: 0
        }
    }
    var y: Int {
        switch self {
        case .topLeft, .top, .topRight: 1
        case .bottomLeft, .bottom, .bottomRight: -1
        default: 0
        }
    }
    var cursorPosition: NSCursor.FrameResizePosition {
        switch self {
        case .topLeft: .topLeft
        case .top: .top
        case .topRight: .topRight
        case .left: .left
        case .right: .right
        case .bottomLeft: .bottomLeft
        case .bottom: .bottom
        case .bottomRight: .bottomRight
        }
    }
    static let border: CGFloat = 11
    static let corner: CGFloat = 24

    func frame(in size: CGSize) -> CGRect {
        let width = x == 0 ? size.width - Self.corner * 2 : (y == 0 ? Self.border : Self.corner)
        let height = y == 0 ? size.height - Self.corner * 2 : (x == 0 ? Self.border : Self.corner)
        return CGRect(x: x < 0 ? 0 : (x > 0 ? size.width - width : Self.corner),
                      y: y < 0 ? 0 : (y > 0 ? size.height - height : Self.corner), width: width, height: height)
    }

    func origin(holding frame: CGRect, size: CGSize) -> CGPoint {
        CGPoint(x: x < 0 ? frame.maxX - size.width : (x > 0 ? frame.minX : frame.midX - size.width / 2),
                y: y < 0 ? frame.maxY - size.height : (y > 0 ? frame.minY : frame.midY - size.height / 2))
    }
}

@MainActor
final class KeyboardResizeHandle: NSView {
    weak var keyboard: OPDKeyboardController?
    let edge: FloatingResizeEdge?
    private var drag: (origin: CGPoint, start: KeyboardSize.Start, direct: Bool)?
    private var lastDirect: CFTimeInterval = -1

    init(edge: FloatingResizeEdge? = nil) {
        self.edge = edge
        super.init(frame: .zero)
        allowedTouchTypes = [.direct]
        let touch = OPDPointerTouchGesture()
        touch.onDown = { [weak self] point in
            guard let self else { return }
            self.lastDirect = CACurrentMediaTime()
            self.begin(at: self.screenPoint(point), direct: true)
        }
        touch.onMove = { [weak self] point in
            guard let self else { return }
            self.move(to: self.screenPoint(point), direct: true)
        }
        touch.onUp = { [weak self] point, cancelled in
            guard let self else { return }
            self.lastDirect = CACurrentMediaTime()
            if !cancelled { self.move(to: self.screenPoint(point), direct: true) }
            self.finish(cancelled: cancelled, direct: true)
        }
        addGestureRecognizer(touch)
        setAccessibilityLabel(edge == nil ? "拖动上边缘调整键盘高度" : "拖动调整键盘大小")
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .frameResize(position: edge?.cursorPosition ?? .top, directions: .all))
    }

    private func screenPoint(_ local: CGPoint) -> CGPoint {
        window?.convertPoint(toScreen: convert(local, to: nil)) ?? local
    }

    override func mouseDown(with event: NSEvent) {
        guard CACurrentMediaTime() - lastDirect > 0.10 else { return }
        begin(at: NSEvent.mouseLocation, direct: false)
    }
    override func mouseDragged(with event: NSEvent) { move(to: NSEvent.mouseLocation, direct: false) }
    override func mouseUp(with event: NSEvent) {
        move(to: NSEvent.mouseLocation, direct: false)
        finish(cancelled: false, direct: false)
    }

    func begin(at point: CGPoint, direct: Bool) {
        guard drag == nil, let keyboard, keyboard.isVisible,
              (keyboard.presentationMode == .floating) == (edge != nil) else { return }
        drag = (point, keyboard.resizeStart, direct)
    }

    func move(to point: CGPoint, direct: Bool) {
        guard let drag, drag.direct == direct, let keyboard else { return }
        let delta = CGPoint(x: point.x - drag.origin.x, y: point.y - drag.origin.y)
        let size = drag.start.dragged(by: delta, edge: edge)
        if let edge {
            keyboard.setFloatingSize(width: size.width, height: size.height, from: drag.start.frame, edge: edge)
        } else {
            keyboard.setSizePercent(size.height, from: drag.start.frame)
        }
    }

    func finish(cancelled: Bool, direct: Bool) {
        guard let drag, drag.direct == direct else { return }
        if cancelled {
            if let edge {
                keyboard?.setFloatingSize(width: drag.start.percent, height: drag.start.heightPercent,
                                          from: drag.start.frame, edge: edge)
            } else {
                keyboard?.setSizePercent(drag.start.percent)
            }
        }
        resetDrag()
    }

    func resetDrag() {
        drag = nil
    }
}

@MainActor
final class FloatingKeyboardDragView: NSView {
    weak var keyboard: OPDKeyboardController?
    var canDrag: ((CGPoint) -> Bool)?
    private var drag: (start: CGPoint, origin: CGPoint, direct: Bool)?
    private var moved = false
    private var lastDirect: CFTimeInterval = -1

    init() {
        super.init(frame: .zero)
        allowedTouchTypes = [.direct]
        let touch = OPDPointerTouchGesture()
        touch.onDown = { [weak self] point in
            guard let self else { return }
            self.lastDirect = CACurrentMediaTime()
            self.begin(at: self.screenPoint(point), direct: true)
        }
        touch.onMove = { [weak self] point in
            guard let self else { return }
            self.move(to: self.screenPoint(point), direct: true)
        }
        touch.onUp = { [weak self] point, cancelled in
            guard let self else { return }
            self.lastDirect = CACurrentMediaTime()
            if !cancelled { self.move(to: self.screenPoint(point), direct: true) }
            self.finish(cancelled: cancelled, direct: true)
        }
        addGestureRecognizer(touch)
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard super.hitTest(point) != nil, canDrag?(convert(point, from: superview)) == true else { return nil }
        return self
    }

    private func screenPoint(_ local: CGPoint) -> CGPoint {
        window?.convertPoint(toScreen: convert(local, to: nil)) ?? local
    }

    override func mouseDown(with event: NSEvent) {
        guard CACurrentMediaTime() - lastDirect > 0.10 else { return }
        begin(at: NSEvent.mouseLocation, direct: false)
    }
    override func mouseDragged(with event: NSEvent) { move(to: NSEvent.mouseLocation, direct: false) }
    override func mouseUp(with event: NSEvent) {
        move(to: NSEvent.mouseLocation, direct: false)
        finish(cancelled: false, direct: false)
    }

    func begin(at point: CGPoint, direct: Bool) {
        guard drag == nil, let keyboard, keyboard.isVisible, keyboard.presentationMode == .floating else { return }
        drag = (point, keyboard.currentPanelFrame.origin, direct)
    }

    func move(to point: CGPoint, direct: Bool) {
        guard let drag, drag.direct == direct else { return }
        let delta = CGPoint(x: point.x - drag.start.x, y: point.y - drag.start.y)
        if !moved {
            guard hypot(delta.x, delta.y) >= 5 else { return }
            moved = true
            keyboard?.prepareFloatingMove()
        }
        keyboard?.moveFloating(from: drag.origin, by: delta)
    }

    func finish(cancelled: Bool, direct: Bool) {
        guard let drag, drag.direct == direct else { return }
        if cancelled && moved { keyboard?.moveFloating(from: drag.origin, by: .zero) }
        resetDrag()
    }

    func resetDrag() {
        drag = nil
        moved = false
    }
}

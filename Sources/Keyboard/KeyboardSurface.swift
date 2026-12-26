// SPDX-License-Identifier: BSD-2-Clause-Patent
// Surface shared by the desktop keyboard and the isolated login target.
import AppKit
import QuartzCore

enum OPDInputContextKind: Int, Equatable, Sendable {
    case normal = 0
    case url = 1
    case email = 2
    case search = 3
    case password = 4
    case terminal = 5
    case messaging = 6

    var returnKeyLabel: String {
        switch self {
        case .url:       return "前往"
        case .search:    return "搜索"
        case .messaging: return "发送"
        case .password, .email: return "完成"
        case .terminal, .normal: return "换行"
        }
    }

    var returnKeySymbol: String {
        switch self {
        case .url:       return "arrow.right"
        case .search:    return "magnifyingglass"
        case .messaging: return "paperplane.fill"
        case .password, .email: return "checkmark"
        case .terminal, .normal: return "return"
        }
    }
}

@MainActor
final class OPDPointerTouchGesture: NSGestureRecognizer {
    var onDown: ((NSPoint) -> Void)?
    var onMove: ((NSPoint) -> Void)?
    var onUp: ((NSPoint, Bool) -> Void)?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        allowedTouchTypes = [.direct]
        delaysPrimaryMouseButtonEvents = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    override func touchesBegan(with event: NSEvent) {
        guard let v = view, let t = event.touches(matching: .began, in: v).first else { return }
        onDown?(t.location(in: v))
        if state == .possible { state = .began }
    }

    override func touchesMoved(with event: NSEvent) {
        guard let v = view, let t = event.touches(matching: .moved, in: v).first else { return }
        onMove?(t.location(in: v))
        if state == .began || state == .changed { state = .changed }
    }

    override func touchesEnded(with event: NSEvent) {
        guard let v = view, let t = event.touches(matching: .ended, in: v).first else {
            onUp?(.zero, true)
            state = .ended
            return
        }
        onUp?(t.location(in: v), false)
        state = .ended
    }

    override func touchesCancelled(with event: NSEvent) {
        onUp?(.zero, true)
        state = .cancelled
    }
}

enum OPDKeyboardPresentationMode: Int, CaseIterable {
    case docked = 0
    case floating = 1
    case split = 2

    var label: String {
        switch self {
        case .docked:   return "停靠"
        case .floating: return "悬浮"
        case .split:    return "分体"
        }
    }

    var symbol: String {
        switch self {
        case .docked:   return "rectangle.bottomhalf.inset.filled"
        case .floating: return "macwindow.on.rectangle"
        case .split:    return "rectangle.split.2x1"
        }
    }
}

// -----------------------------------------------------------------------------
// Strictly Non-Activating Transparent Floating Panel (NEVER steals key focus!)
// -----------------------------------------------------------------------------
final class OPDNonActivatingPanel: NSPanel {
    #if ERHAI_HEADLESS
    // Exercise actual content views and window geometry without ordering any window onscreen.
    override func orderFrontRegardless() {}
    #endif
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// -----------------------------------------------------------------------------
// Lightweight GPU-Composited Liquid Glass Backdrop View (Adaptive Light / Dark)
// Replaces full-width real-time `.glassEffect` + `.shadow` shader resampling
// while preserving crisp continuous-corner translucent Liquid Glass optics.
// -----------------------------------------------------------------------------
@MainActor
final class OPDKeyboardBackdropView: NSView {
    private let rootLayer = CALayer()
    private let card = CAGradientLayer()
    private let sheen = CAGradientLayer()
    private let splitMask = CAShapeLayer()

    private var isDark: Bool = true
    private var isFloating: Bool = false
    private var cornerRadius: CGFloat = 20
    private var isSplit: Bool = false

    override var isFlipped: Bool { false }
    override var isOpaque: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        rootLayer.backgroundColor = nil
        rootLayer.isOpaque = false
        layer = rootLayer
        wantsLayer = true

        card.cornerCurve = .continuous
        card.startPoint = CGPoint(x: 0.5, y: 1.0) // top in non-flipped CALayer
        card.endPoint = CGPoint(x: 0.5, y: 0.0)   // bottom
        sheen.cornerCurve = .continuous
        sheen.startPoint = CGPoint(x: 0.5, y: 1.0)
        sheen.endPoint = CGPoint(x: 0.5, y: 0.0)
        sheen.masksToBounds = true
        card.addSublayer(sheen)
        rootLayer.addSublayer(card)
        applyAppearanceAndLayout()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    func configure(isDark: Bool, isFloating: Bool, cornerRadius: CGFloat, isSplit: Bool) {
        self.isDark = isDark
        self.isFloating = isFloating
        self.cornerRadius = cornerRadius
        self.isSplit = isSplit
        applyAppearanceAndLayout()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        applyAppearanceAndLayout()
    }

    private func applyAppearanceAndLayout() {
        let pal = OPDKeyboardPalette.resolve(isDark: isDark, isFloating: isFloating)
        // Slightly richer translucent body compensates for removing real-time backdrop blur
        // while preserving >= 4.5:1 WCAG contrast and subtle Liquid Glass depth.
        let baseAlpha = min(0.95, pal.backdropTint.a + (isFloating ? 0.05 : 0.09))
        let topColor: CGColor
        let botColor: CGColor
        let sheenTop: CGColor
        let sheenMid: CGColor
        if isDark {
            topColor = CGColor(srgbRed: pal.backdropTint.r + 0.04, green: pal.backdropTint.g + 0.04, blue: pal.backdropTint.b + 0.05, alpha: baseAlpha)
            botColor = CGColor(srgbRed: pal.backdropTint.r, green: pal.backdropTint.g, blue: pal.backdropTint.b, alpha: min(0.96, baseAlpha + 0.03))
            sheenTop = CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.10)
            sheenMid = CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.0)
        } else {
            topColor = CGColor(srgbRed: min(1.0, pal.backdropTint.r + 0.08), green: min(1.0, pal.backdropTint.g + 0.08), blue: min(1.0, pal.backdropTint.b + 0.08), alpha: baseAlpha)
            botColor = CGColor(srgbRed: pal.backdropTint.r, green: pal.backdropTint.g, blue: pal.backdropTint.b, alpha: min(0.96, baseAlpha + 0.03))
            sheenTop = CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.36)
            sheenMid = CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.0)
        }
        let inset: CGFloat = 4.0
        let content = bounds.insetBy(dx: inset, dy: inset)
        guard content.width > 8, content.height > 8 else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        card.frame = content
        card.cornerRadius = cornerRadius
        card.colors = [topColor, botColor]

        let localBounds = CGRect(origin: .zero, size: content.size)
        sheen.frame = localBounds
        sheen.cornerRadius = cornerRadius
        sheen.locations = [0, NSNumber(value: Double(min(1, 28 / content.height)))]
        sheen.colors = [sheenTop, sheenMid]

        if isSplit {
            // Leave the whole candidate strip backed, even above the transparent gap.
            // Draw the same cutout as the two hit windows, with rounded inner corners.
            let keys = ErhaiDisplay.content(in: bounds.size, floating: false).keys
            let wings = ErhaiDisplay.wings(in: CGRect(origin: .zero, size: keys.size))
            let a = wings[0].maxX, b = wings[1].minX, h = keys.height
            let r = min(cornerRadius, (b - a) / 2, h / 2)
            let path = CGMutablePath()
            path.move(to: .zero)
            path.addLine(to: CGPoint(x: a - r, y: 0))
            path.addQuadCurve(to: CGPoint(x: a, y: r), control: CGPoint(x: a, y: 0))
            path.addLine(to: CGPoint(x: a, y: h - r))
            path.addQuadCurve(to: CGPoint(x: a + r, y: h), control: CGPoint(x: a, y: h))
            path.addLine(to: CGPoint(x: b - r, y: h))
            path.addQuadCurve(to: CGPoint(x: b, y: h - r), control: CGPoint(x: b, y: h))
            path.addLine(to: CGPoint(x: b, y: r))
            path.addQuadCurve(to: CGPoint(x: b + r, y: 0), control: CGPoint(x: b, y: 0))
            path.addLine(to: CGPoint(x: content.width, y: 0))
            path.addLine(to: CGPoint(x: content.width, y: content.height))
            path.addLine(to: CGPoint(x: 0, y: content.height))
            path.closeSubpath()
            splitMask.frame = card.bounds
            splitMask.path = path
            card.mask = splitMask
        } else {
            card.mask = nil
        }

        CATransaction.commit()
    }
}

// The optional click uses an installed macOS effect. No engine, microphone,
// background playback or generated sound assets are required.
@MainActor
final class OPDKeySoundEngine {
    enum ClickStyle { case letter, modifier, delete, space }
    var enabled = false
    private var visible = false
    func resume() { visible = true }
    func suspend() { visible = false }
    func play(_ style: ClickStyle) {
        #if !ERHAI_SIMULATED
        guard enabled && visible else { return }
        NSSound(named: style == .delete ? "Pop" : "Tink")?.play()
        #endif
    }
}

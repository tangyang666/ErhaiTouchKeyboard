// SPDX-License-Identifier: BSD-2-Clause-Patent
import AppKit

enum ErhaiDisplay {
    // Reuse one bitmap across the normal pinch range. Only allocate larger
    // textures when the keyboard actually crosses a larger zoom level.
    @MainActor static func bitmapScale(for view: NSView, floating: Bool) -> CGFloat {
        let backing = max(1, view.window?.backingScaleFactor ?? 2)
        guard floating else { return backing }
        let scale = abs(view.convert(CGSize(width: 1, height: 1), to: nil).width)
        return backing * (scale <= 1.5 ? 1.5 : ceil(scale))
    }

    /// NSScreen.main follows the focused window, including external displays.
    @MainActor static var screen: NSScreen? {
        NSScreen.screens.first { displayID($0).map { CGDisplayIsBuiltin($0) != 0 } ?? false }
            ?? NSScreen.screens.first
    }

    @MainActor private static func displayID(_ screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    @MainActor static func rotation(_ screen: NSScreen) -> Int {
        guard let id = displayID(screen) else { return 0 }
        return (Int(CGDisplayRotation(id).rounded()) + 360) % 360
    }

    // TouchNative.h:7-8 and TouchRotation.h:14-23. Only bare HID coordinates
    // need rotating. AppKit direct touches arrive in view coordinates.
    static func appKitPoint(x: Double, y: Double, frame: CGRect, rotation: Int) -> CGPoint {
        let point: (Double, Double)
        switch rotation {
        case 90:  point = (1 - y, x)
        case 180: point = (1 - x, 1 - y)
        case 270: point = (y, 1 - x)
        default:  point = (x, y)
        }
        return CGPoint(x: frame.minX + point.0 * frame.width,
                       y: frame.maxY - point.1 * frame.height)
    }

    // The reference Mini uses 33.5% / 34% of landscape height. Scale against
    // the physical short edge in both orientations, independently of the Dock.
    private static func baseSize(mode: OPDKeyboardPresentationMode, screen: CGRect) -> CGSize {
        let short = min(screen.width, screen.height)
        if mode == .floating {
            let width = max(352, short / 3)
            return CGSize(width: width, height: width * 258 / 352)
        }
        return CGSize(width: screen.width, height: max(236, short * (mode == .split ? 0.34 : 0.335)))
    }

    static func limits(mode: OPDKeyboardPresentationMode, screen: CGRect, visible: CGRect) -> KeyboardSize.Limits {
        let base = baseSize(mode: mode, screen: screen)
        let usable = visible.insetBy(dx: 6, dy: 6)
        let height = max(100, Int(ceil(usable.height * 100 / base.height)))
        let width = mode == .floating ? max(100, Int(ceil(usable.width * 100 / base.width))) : height
        return KeyboardSize.Limits(width: width, height: height)
    }

    static func frame(mode: OPDKeyboardPresentationMode, screen: CGRect, visible: CGRect,
                      floatingOrigin: CGPoint? = nil, percent: Int = 100, heightPercent: Int? = nil) -> CGRect {
        let base = baseSize(mode: mode, screen: screen)
        let factor = CGFloat(max(KeyboardSize.minimum, percent)) / 100
        let usable = visible.insetBy(dx: 6, dy: 6)
        if mode == .floating {
            let heightFactor = CGFloat(max(KeyboardSize.minimum, heightPercent ?? percent)) / 100
            let size = CGSize(width: floor(min(usable.width, base.width * factor)),
                              height: floor(min(usable.height, base.height * heightFactor)))
            let pos = floatingOrigin ?? CGPoint(x: visible.maxX - size.width - 16, y: visible.minY + 18)
            return CGRect(x: max(ceil(usable.minX), min(round(pos.x), floor(usable.maxX - size.width))),
                          y: max(ceil(usable.minY), min(round(pos.y), floor(usable.maxY - size.height))),
                          width: size.width, height: size.height)
        }
        let height = min(usable.height, base.height * factor)
        return CGRect(x: ceil(usable.minX), y: ceil(usable.minY),
                      width: floor(usable.maxX) - ceil(usable.minX), height: floor(height))
    }

    static func content(in size: CGSize, floating: Bool) -> (bar: CGRect, keys: CGRect, grip: CGRect) {
        let inset: CGFloat = 4
        let barInset = floating ? FloatingResizeEdge.corner : inset
        let barHeight: CGFloat = floating ? 38 : 40
        let top: CGFloat = floating ? FloatingResizeEdge.border : 14
        let height = max(20, size.height - top - inset - barHeight)
        let grip = floating ? FloatingResizeEdge.bottomRight.frame(in: size)
                            : CGRect(x: 0, y: size.height - top, width: size.width, height: top)
        return (CGRect(x: barInset, y: inset + height, width: max(20, size.width - barInset * 2), height: barHeight),
                CGRect(x: inset, y: inset, width: max(20, size.width - inset * 2), height: height), grip)
    }

    static let wingFraction: CGFloat = 0.405
    static func wings(in frame: CGRect) -> [CGRect] {
        let w = round(frame.width * wingFraction)
        return [CGRect(x: frame.minX, y: frame.minY, width: w, height: frame.height),
                CGRect(x: frame.maxX - w, y: frame.minY, width: w, height: frame.height)]
    }
}

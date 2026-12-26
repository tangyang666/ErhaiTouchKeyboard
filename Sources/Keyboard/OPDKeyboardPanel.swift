// SPDX-License-Identifier: BSD-2-Clause-Patent
// Non-activating Mini Liquid Glass keyboard panel,
// Floating Mini Mode, Adaptive Light/Dark Appearance, Carbon TIS Globe Picker,
// Extended Variant Bubble, and Optional Edge Trigger Capsule.
//
// STRICT VISUAL RULE: 100% macOS native SF Symbols — ZERO Emoji characters.

import AppKit
import Combine
import CoreGraphics
import Foundation
import QuartzCore
import SwiftUI

// -----------------------------------------------------------------------------
// Stage 1 (P0): Zero-Allocation Pre-Warmed CoreGraphics Variants Bar
// Replaces destructive NSHostingView(.glassEffect) recreation on every 40 pt scrub!
// -----------------------------------------------------------------------------
final class OPDVariantsBarView: NSView {
    var variants: [OPDKeyVariant] = [] { didSet { needsDisplay = true } }
    var selectedIndex: Int = 0 { didSet { if oldValue != selectedIndex { needsDisplay = true } } }
    var isDark: Bool = true { didSet { if oldValue != isDark { needsDisplay = true } } }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setShouldSmoothFonts(true)

        let card = bounds.insetBy(dx: 4, dy: 4)
        let bgPath = NSBezierPath(roundedRect: card, xRadius: 14, yRadius: 14)
        (isDark ? NSColor(calibratedWhite: 0.16, alpha: 0.94) : NSColor(calibratedWhite: 0.97, alpha: 0.96)).setFill()
        bgPath.fill()
        (isDark ? NSColor.white.withAlphaComponent(0.24) : NSColor.black.withAlphaComponent(0.14)).setStroke()
        bgPath.lineWidth = 0.8
        bgPath.stroke()

        let cellW: CGFloat = 38.0
        let cellH: CGFloat = card.height - 10.0
        let startX: CGFloat = card.minX + 6.0
        let cellY: CGFloat = card.minY + 5.0
        let font = NSFont.systemFont(ofSize: 20, weight: .medium)

        for (idx, v) in variants.enumerated() {
            let r = NSRect(x: startX + CGFloat(idx) * cellW, y: cellY, width: cellW - 2, height: cellH)
            let isSel = (idx == selectedIndex)
            if isSel {
                let sp = NSBezierPath(roundedRect: r, xRadius: 9, yRadius: 9)
                NSColor(calibratedRed: 0.04, green: 0.52, blue: 1.0, alpha: 0.96).setFill()
                sp.fill()
            }
            let fg: NSColor = isSel ? .white : (isDark ? .white : NSColor(calibratedWhite: 0.1, alpha: 0.96))
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: fg]
            let label = v.display as NSString
            let sz = label.size(withAttributes: attrs)
            label.draw(at: NSPoint(x: round(r.midX - sz.width * 0.5), y: round(r.midY - sz.height * 0.5)), withAttributes: attrs)
        }
    }
}

// -----------------------------------------------------------------------------
// Ultra-Fast GPU-Composited Key Callout Overlay (iPadOS Magnified Preview)
// - Layer-hosting root NSView (0 backing store on full overlay panel!)
// - Single reused GPU CALayer with explicit shadowPath (NO CPU NSShadow blur!)
// - Cached glyph CGImages + fixed-frame overlay panel (0 _windowMoved IPC per tap!)
// -----------------------------------------------------------------------------
@MainActor
final class OPDKeyCalloutOverlayView: NSView {
    private static let noImplicitActions: [String: CAAction] = [
        "position": NSNull(),
        "bounds": NSNull(),
        "contents": NSNull(),
        "contentsScale": NSNull(),
        "hidden": NSNull(),
        "shadowColor": NSNull(),
        "shadowOpacity": NSNull(),
        "shadowPath": NSNull(),
    ]
    private static let nativeBgraBitmapInfo: UInt32 =
        CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

    private let rootLayer = CALayer()
    private let bubbleLayer = CALayer()
    private var glyphCache: [String: CGImage] = [:]
    private var lastIsDark: Bool?

    override var isFlipped: Bool { false }
    override var isOpaque: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        rootLayer.actions = Self.noImplicitActions
        rootLayer.backgroundColor = nil
        rootLayer.isOpaque = false
        layer = rootLayer
        wantsLayer = true

        bubbleLayer.actions = Self.noImplicitActions
        bubbleLayer.isHidden = true
        bubbleLayer.contentsGravity = .resize
        bubbleLayer.shadowColor = CGColor(gray: 0.0, alpha: 1.0)
        bubbleLayer.shadowOffset = CGSize(width: 0, height: -2.0)
        bubbleLayer.shadowRadius = 6.0
        rootLayer.addSublayer(bubbleLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    func setDark(_ isDark: Bool) {
        guard lastIsDark != isDark else { return }
        lastIsDark = isDark
        glyphCache.removeAll(keepingCapacity: true)
    }

    func show(text: String, isFlick: Bool, isDark: Bool, localRect: NSRect) {
        setDark(isDark)
        let scale = max(1.0, window?.backingScaleFactor ?? 2.0)
        let cardRect = NSRect(x: 5, y: 5, width: max(1, localRect.width - 10), height: max(1, localRect.height - 10))
        let img = cachedBubbleImage(text: text, isFlick: isFlick, isDark: isDark, size: localRect.size, cardRect: cardRect, scale: scale)

        // Update directly without CATransaction.begin()/commit() so callout + key highlight
        // coalesce into the RunLoop's single vsync-aligned CA commit!
        bubbleLayer.frame = localRect
        bubbleLayer.contentsScale = scale
        if (bubbleLayer.contents as AnyObject?) !== (img as AnyObject?) {
            bubbleLayer.contents = img
        }
        bubbleLayer.shadowOpacity = isDark ? 0.45 : 0.24
        bubbleLayer.shadowPath = CGPath(roundedRect: cardRect, cornerWidth: 12.0, cornerHeight: 12.0, transform: nil)
        if bubbleLayer.isHidden { bubbleLayer.isHidden = false }
    }

    func hide() {
        guard !bubbleLayer.isHidden else { return }
        bubbleLayer.isHidden = true
    }

    private func cachedBubbleImage(
        text: String,
        isFlick: Bool,
        isDark: Bool,
        size: NSSize,
        cardRect: NSRect,
        scale: CGFloat
    ) -> CGImage? {
        let key = "\(text)|\(isFlick ? 1 : 0)|\(isDark ? 1 : 0)|\(Int(round(size.width)))x\(Int(round(size.height)))@\(Int((scale * 10).rounded()))"
        if let hit = glyphCache[key] { return hit }
        let pxW = max(1, Int(round(size.width * scale)))
        let pxH = max(1, Int(round(size.height * scale)))
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: pxW,
                height: pxH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: cs,
                bitmapInfo: Self.nativeBgraBitmapInfo
              ) else { return nil }

        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1.0, y: -1.0)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setShouldSmoothFonts(true)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)

        let corner: CGFloat = 12.0
        let path = NSBezierPath(roundedRect: cardRect, xRadius: corner, yRadius: corner)
        let fill: NSColor
        if isFlick {
            fill = NSColor(calibratedRed: 0.04, green: 0.52, blue: 1.0, alpha: 0.96)
        } else if isDark {
            fill = NSColor(calibratedWhite: 0.24, alpha: 0.97)
        } else {
            fill = NSColor(calibratedWhite: 0.99, alpha: 0.98)
        }
        fill.setFill()
        path.fill()

        let rim = isFlick
            ? NSColor.white.withAlphaComponent(0.45)
            : (isDark ? NSColor.white.withAlphaComponent(0.32) : NSColor.black.withAlphaComponent(0.14))
        rim.setStroke()
        path.lineWidth = 0.8
        path.stroke()

        let fg: NSColor = (isFlick || isDark) ? .white : NSColor(calibratedWhite: 0.08, alpha: 0.98)
        let fontSize: CGFloat = text.count > 1 ? 20.0 : 28.0
        let font = NSFont.systemFont(ofSize: fontSize, weight: isFlick ? .semibold : .regular)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: fg]
        let sz = (text as NSString).size(withAttributes: attrs)
        let pt = NSPoint(x: round(cardRect.midX - sz.width * 0.5), y: round(cardRect.midY - sz.height * 0.5))
        (text as NSString).draw(at: pt, withAttributes: attrs)

        NSGraphicsContext.restoreGraphicsState()
        guard let img = ctx.makeImage() else { return nil }
        if glyphCache.count >= 96 {
            glyphCache.removeAll(keepingCapacity: true)
        }
        glyphCache[key] = img
        return img
    }
}

enum OPDKeyboardThemeMode: Int, CaseIterable {
    case system = 0
    case light = 1
    case dark = 2

    var label: String {
        switch self {
        case .system: return "自动"
        case .light:  return "浅色"
        case .dark:   return "深色"
        }
    }

    var symbol: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light:  return "sun.max.fill"
        case .dark:   return "moon.fill"
        }
    }
}

// -----------------------------------------------------------------------------
// Non-Activating Liquid Glass Popover (Globe IME Picker / Dock-Float Menu / Variants)
// -----------------------------------------------------------------------------
@available(macOS 26.0, *)
private struct OPDGlobePickerView: View {
    let sources: [OPDInputSourceItem]
    let isDark: Bool
    let onSelect: (String) -> Void

    var body: some View {
        let tint = isDark ? Color.black.opacity(0.36) : Color.white.opacity(0.72)
        VStack(alignment: .leading, spacing: 3) {
            ForEach(sources) { src in
                Button {
                    onSelect(src.id)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: src.isSelected ? "checkmark" : "globe")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(src.isSelected ? Color(red: 0.04, green: 0.52, blue: 1.0) : (isDark ? .white.opacity(0.65) : .black.opacity(0.55)))
                            .frame(width: 14)
                        Text(src.localizedName)
                            .font(.system(size: 12.5, weight: src.isSelected ? .semibold : .regular))
                            .foregroundStyle(isDark ? .white : Color(white: 0.10))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        src.isSelected
                            ? Color(red: 0.04, green: 0.52, blue: 1.0).opacity(isDark ? 0.24 : 0.14)
                            : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(7)
        .frame(minWidth: 168)
        .glassEffect(.regular.tint(tint), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(6)
        .environment(\.colorScheme, isDark ? .dark : .light)
    }
}

// -----------------------------------------------------------------------------
// Remote-Desktop Style macOS Desktop Combo Deck Popover (Non-Activating Liquid Glass)
// One-tap macOS Window / Mission Control / Edit / System / Terminal shortcuts!
// -----------------------------------------------------------------------------
private struct OPDComboDeckItem: Identifiable {
    let id: String
    let keys: String
    let title: String
    let mods: UInt8
    let usage: UInt8
}

@available(macOS 26.0, *)
private struct OPDComboDeckPopoverView: View {
    let isDark: Bool
    let pinned: [OPDCustomShortcut]
    let onFire: (UInt8, UInt8) -> Void
    let onClose: () -> Void

    private static let sections: [(title: String, icon: String, items: [OPDComboDeckItem])] = [
        ("窗口与多任务", "macwindow.on.rectangle", [
            .init(id: "w_tab",   keys: "⌘Tab",  title: "切应用",   mods: OPDHidMod.cmd,                  usage: OPDHidKey.tab),
            .init(id: "w_win",   keys: "⌘`",    title: "切同窗",   mods: OPDHidMod.cmd,                  usage: OPDHidKey.grave),
            .init(id: "w_mc",    keys: "⌃↑",    title: "调度中心", mods: OPDHidMod.ctrl,                 usage: OPDHidKey.upArrow),
            .init(id: "w_full",  keys: "⌃⌘F",   title: "全屏",     mods: OPDHidMod.ctrl | OPDHidMod.cmd, usage: OPDHidKey.f),
            .init(id: "w_left",  keys: "⌃←",    title: "左桌面",   mods: OPDHidMod.ctrl,                 usage: OPDHidKey.leftArrow),
            .init(id: "w_right", keys: "⌃→",    title: "右桌面",   mods: OPDHidMod.ctrl,                 usage: OPDHidKey.rightArrow),
            .init(id: "w_hide",  keys: "⌘H",    title: "隐藏",     mods: OPDHidMod.cmd,                  usage: OPDHidKey.h),
            .init(id: "w_min",   keys: "⌘M",    title: "最小化",   mods: OPDHidMod.cmd,                  usage: OPDHidKey.m),
            .init(id: "w_close", keys: "⌘W",    title: "关标签",   mods: OPDHidMod.cmd,                  usage: OPDHidKey.w),
            .init(id: "w_quit",  keys: "⌘Q",    title: "退出应用", mods: OPDHidMod.cmd,                  usage: OPDHidKey.q),
            .init(id: "w_newt",  keys: "⌘T",    title: "新标签",   mods: OPDHidMod.cmd,                  usage: OPDHidKey.t),
            .init(id: "w_neww",  keys: "⌘N",    title: "新建窗口", mods: OPDHidMod.cmd,                  usage: OPDHidKey.n),
        ]),
        ("编辑与开发", "slider.horizontal.3", [
            .init(id: "e_copy",  keys: "⌘C",    title: "复制",     mods: OPDHidMod.cmd,                                   usage: OPDHidKey.c),
            .init(id: "e_paste", keys: "⌘V",    title: "粘贴",     mods: OPDHidMod.cmd,                                   usage: OPDHidKey.v),
            .init(id: "e_plain", keys: "⌥⇧⌘V",  title: "纯文本",   mods: OPDHidMod.opt | OPDHidMod.shift | OPDHidMod.cmd, usage: OPDHidKey.v),
            .init(id: "e_cut",   keys: "⌘X",    title: "剪切",     mods: OPDHidMod.cmd,                                   usage: OPDHidKey.x),
            .init(id: "e_all",   keys: "⌘A",    title: "全选",     mods: OPDHidMod.cmd,                                   usage: OPDHidKey.a),
            .init(id: "e_undo",  keys: "⌘Z",    title: "撤销",     mods: OPDHidMod.cmd,                                   usage: OPDHidKey.z),
            .init(id: "e_redo",  keys: "⇧⌘Z",   title: "重做",     mods: OPDHidMod.shift | OPDHidMod.cmd,                 usage: OPDHidKey.z),
            .init(id: "e_find",  keys: "⌘F",    title: "查找",     mods: OPDHidMod.cmd,                                   usage: OPDHidKey.f),
            .init(id: "e_save",  keys: "⌘S",    title: "保存",     mods: OPDHidMod.cmd,                                   usage: OPDHidKey.s),
            .init(id: "e_rel",   keys: "⌘R",    title: "刷新",     mods: OPDHidMod.cmd,                                   usage: OPDHidKey.r),
            .init(id: "e_pal",   keys: "⇧⌘P",   title: "命令板",   mods: OPDHidMod.shift | OPDHidMod.cmd,                 usage: OPDHidKey.p),
            .init(id: "e_pref",  keys: "⌘,",    title: "设置",     mods: OPDHidMod.cmd,                                   usage: OPDHidKey.comma),
        ]),
        ("系统与终端", "terminal", [
            .init(id: "s_spot",  keys: "⌘Space", title: "聚焦搜索", mods: OPDHidMod.cmd,                  usage: OPDHidKey.space),
            .init(id: "s_shot4", keys: "⇧⌘4",    title: "区域截屏", mods: OPDHidMod.shift | OPDHidMod.cmd,usage: OPDHidKey.num4),
            .init(id: "s_shot5", keys: "⇧⌘5",    title: "录屏工具", mods: OPDHidMod.shift | OPDHidMod.cmd,usage: OPDHidKey.num5),
            .init(id: "s_fq",    keys: "⌥⌘Esc",  title: "强制退出", mods: OPDHidMod.opt | OPDHidMod.cmd,  usage: OPDHidKey.escape),
            .init(id: "s_dock",  keys: "⌥⌘D",    title: "程序坞",   mods: OPDHidMod.opt | OPDHidMod.cmd,  usage: OPDHidKey.d),
            .init(id: "s_lock",  keys: "⌃⌘Q",    title: "立即锁屏", mods: OPDHidMod.ctrl | OPDHidMod.cmd, usage: OPDHidKey.q),
            .init(id: "s_cc",    keys: "⌃C",     title: "终端中断", mods: OPDHidMod.ctrl,                 usage: OPDHidKey.c),
            .init(id: "s_cd",    keys: "⌃D",     title: "EOF 退出", mods: OPDHidMod.ctrl,                 usage: OPDHidKey.d),
            .init(id: "s_ck",    keys: "⌘K",     title: "清屏",     mods: OPDHidMod.cmd,                  usage: OPDHidKey.k),
            .init(id: "s_tterm", keys: "⌃`",     title: "切终端",   mods: OPDHidMod.ctrl,                 usage: OPDHidKey.grave),
            .init(id: "s_fdel",  keys: "Del",    title: "前向删",   mods: 0,                              usage: OPDHidKey.forwardDelete),
            .init(id: "s_esc",   keys: "Esc",    title: "退出/取消", mods: 0,                             usage: OPDHidKey.escape),
        ]),
    ]

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 4)

    var body: some View {
        let tint = isDark ? Color.black.opacity(0.42) : Color.white.opacity(0.84)
        let fg: Color = isDark ? .white : Color(white: 0.10)
        let subFg: Color = isDark ? .white.opacity(0.66) : Color(white: 0.36)
        let tileBg: Color = isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.06)

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "command.square.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(red: 0.04, green: 0.52, blue: 1.0))
                Text("macOS 桌面常用组合键")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(fg)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(subFg)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                ForEach(pinned.indices, id: \.self) { index in
                    let key = pinned[index]
                    Button { onFire(key.mods, key.usage) } label: {
                        Label(key.label, systemImage: key.symbol ?? "command")
                            .font(.system(size: 12, weight: .medium))
                            .frame(maxWidth: .infinity, minHeight: 24)
                    }
                    .buttonStyle(.glass)
                }
            }
            ForEach(Array(Self.sections.enumerated()), id: \.offset) { _, sec in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Image(systemName: sec.icon)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(subFg)
                        Text(sec.title)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(subFg)
                    }
                    LazyVGrid(columns: columns, spacing: 4) {
                        ForEach(sec.items) { item in
                            Button {
                                onFire(item.mods, item.usage)
                            } label: {
                                VStack(spacing: 1) {
                                    Text(item.keys)
                                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(fg)
                                        .lineLimit(1)
                                    Text(item.title)
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(subFg)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                                .padding(.horizontal, 3)
                                .background(tileBg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(11)
        .frame(width: 424)
        .glassEffect(.regular.tint(tint), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(6)
        .environment(\.colorScheme, isDark ? .dark : .light)
    }
}

@available(macOS 26.0, *)
private struct OPDDockFloatMenuView: View {
    let currentMode: OPDKeyboardPresentationMode
    let isDark: Bool
    let onChoose: (OPDKeyboardPresentationMode) -> Void
    let onDismiss: () -> Void

    var body: some View {
        let tint = isDark ? Color.black.opacity(0.36) : Color.white.opacity(0.72)
        VStack(alignment: .leading, spacing: 3) {
            menuRow(icon: "rectangle.bottomhalf.inset.filled", title: "停靠底部全宽", selected: currentMode == .docked) {
                onChoose(.docked)
            }
            menuRow(icon: "macwindow.on.rectangle", title: "悬浮迷你键盘", selected: currentMode == .floating) {
                onChoose(.floating)
            }
            menuRow(icon: "rectangle.split.2x1", title: "分体拇指键盘", selected: currentMode == .split) {
                onChoose(.split)
            }
            menuRow(icon: "keyboard.chevron.compact.down", title: "缩小为按钮", selected: false) {
                onDismiss()
            }
        }
        .padding(7)
        .frame(width: 162)
        .glassEffect(.regular.tint(tint), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(6)
        .environment(\.colorScheme, isDark ? .dark : .light)
    }

    private func menuRow(icon: String, title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: selected ? "checkmark" : icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(selected ? Color(red: 0.04, green: 0.52, blue: 1.0) : (isDark ? .white : Color(white: 0.12)))
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                    .foregroundStyle(isDark ? .white : Color(white: 0.10))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                selected ? Color(red: 0.04, green: 0.52, blue: 1.0).opacity(isDark ? 0.24 : 0.14) : Color.clear,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

@available(macOS 26.0, *)
private struct OPDVariantsBubbleView: View {
    let variants: [OPDKeyVariant]
    let selectedIndex: Int
    let isDark: Bool

    var body: some View {
        let tint = isDark ? Color.black.opacity(0.40) : Color.white.opacity(0.84)
        HStack(spacing: 4) {
            ForEach(Array(variants.enumerated()), id: \.offset) { idx, item in
                let sel = (idx == selectedIndex)
                Text(item.display)
                    .font(.system(size: 17, weight: sel ? .semibold : .regular))
                    .foregroundStyle(sel ? .white : (isDark ? .white : Color(white: 0.10)))
                    .frame(width: 34, height: 36)
                    .background(
                        sel ? Color(red: 0.04, green: 0.52, blue: 1.0) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
            }
        }
        .padding(5)
        .glassEffect(.regular.tint(tint), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(5)
        .environment(\.colorScheme, isDark ? .dark : .light)
    }
}

@MainActor
private final class InputAccessButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
private final class InputAccessStrip: NSView {
    private let request: () -> Void
    private let restart: () -> Void
    private lazy var button = InputAccessButton(title: "前往授权", target: self, action: #selector(authorize))
    private lazy var relaunch = InputAccessButton(title: "授权后重启", target: self, action: #selector(restartApp))

    init(request: @escaping () -> Void, restart: @escaping () -> Void) {
        self.request = request
        self.restart = restart
        super.init(frame: .zero)
        let label = NSTextField(labelWithString: "需要辅助功能")
        label.font = .systemFont(ofSize: 13, weight: .medium)

        // A direct touch in the nonactivating keyboard panel need not produce
        // a primary mouse click. Use the same touch recognizer as the toolbar.
        for control in [button, relaunch] {
            control.bezelStyle = .glass
            control.font = .systemFont(ofSize: 12, weight: .semibold)
            control.allowedTouchTypes = [.direct]
            let touch = OPDPointerTouchGesture()
            touch.onUp = { [weak control] point, cancelled in
                guard let control, !cancelled, control.bounds.contains(point) else { return }
                control.performClick(nil)
            }
            control.addGestureRecognizer(touch)
        }

        let row = NSStackView(views: [label, button, relaunch])
        row.spacing = 8
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.centerXAnchor.constraint(equalTo: centerXAnchor),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 84),
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 27),
            relaunch.widthAnchor.constraint(greaterThanOrEqualToConstant: 92),
            relaunch.heightAnchor.constraint(greaterThanOrEqualToConstant: 27),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    func isOverButton(_ point: CGPoint) -> Bool {
        [button, relaunch].contains { $0.bounds.contains($0.convert(point, from: self)) }
    }

    @objc private func authorize() { request() }
    @objc private func restartApp() { restart() }
}

private struct OPDEdgeCapsuleView: View {
    let isDark: Bool

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "keyboard").font(.system(size: 19, weight: .medium))
            Image(systemName: "chevron.up").font(.system(size: 10, weight: .bold))
        }
        .foregroundStyle(.primary)
        .frame(width: 62, height: 42)
        .glassEffect(.regular, in: .capsule)
        .background((isDark ? Color.black : .white).opacity(0.68), in: Capsule())
        .overlay(Capsule().stroke(.primary.opacity(0.18), lineWidth: 0.65))
        .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
        .padding(5)
        .environment(\.colorScheme, isDark ? .dark : .light)
    }
}

@available(macOS 26.0, *)
@MainActor
private final class OPDCapsuleDirectTouchGR: NSGestureRecognizer {
    weak var capsuleView: OPDEdgeCapsuleDragView?

    init(capsuleView: OPDEdgeCapsuleDragView) {
        self.capsuleView = capsuleView
        super.init(target: nil, action: nil)
        allowedTouchTypes = [.direct]
        delaysPrimaryMouseButtonEvents = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not used")
    }

    override func touchesBegan(with event: NSEvent) {
        guard let v = capsuleView, let t = event.touches(matching: .began, in: v).first else { return }
        v.handleDirectDown(localPt: t.location(in: v))
        if state == .possible { state = .began }
    }

    override func touchesMoved(with event: NSEvent) {
        guard let v = capsuleView, let t = event.touches(matching: .moved, in: v).first else { return }
        v.handleDirectMove(localPt: t.location(in: v))
        if state == .began || state == .changed { state = .changed }
    }

    override func touchesEnded(with event: NSEvent) {
        guard let v = capsuleView else { return }
        v.handleDirectUp(cancelled: false)
        state = .ended
    }

    override func touchesCancelled(with event: NSEvent) {
        guard let v = capsuleView else { return }
        v.handleDirectUp(cancelled: true)
        state = .cancelled
    }
}

@available(macOS 26.0, *)
final class OPDEdgeCapsuleDragView: NSView {
    var onTap: (() -> Void)?
    var onDragDelta: ((NSPoint, Bool) -> Void)?
    private var downScreenPt: NSPoint = .zero
    private var lastScreenPt: NSPoint = .zero
    private var moved: Bool = false
    private var lastDirectTouchTime: CFTimeInterval = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        allowedTouchTypes = [.direct]
        addGestureRecognizer(OPDCapsuleDirectTouchGR(capsuleView: self))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not used")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // The SwiftUI host only draws. The wrapper owns the whole tap/drag area.
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func accessibilityPerformPress() -> Bool {
        onTap?()
        return true
    }

    private func screenPt(forLocal pt: NSPoint) -> NSPoint {
        guard let win = window else { return NSEvent.mouseLocation }
        return win.convertPoint(toScreen: convert(pt, to: nil))
    }

    func handleDirectDown(localPt: NSPoint) {
        lastDirectTouchTime = CACurrentMediaTime()
        downScreenPt = screenPt(forLocal: localPt)
        lastScreenPt = downScreenPt
        moved = false
    }

    func handleDirectMove(localPt: NSPoint) {
        lastDirectTouchTime = CACurrentMediaTime()
        let cur = screenPt(forLocal: localPt)
        if hypot(cur.x - downScreenPt.x, cur.y - downScreenPt.y) > 7 {
            moved = true
        }
        if moved {
            onDragDelta?(NSPoint(x: cur.x - lastScreenPt.x, y: cur.y - lastScreenPt.y), false)
            lastScreenPt = cur
        }
    }

    func handleDirectUp(cancelled: Bool) {
        lastDirectTouchTime = CACurrentMediaTime()
        if cancelled {
            moved = false
            return
        }
        if moved {
            onDragDelta?(.zero, true)
        } else {
            onTap?()
        }
        moved = false
    }

    override func mouseDown(with event: NSEvent) {
        if (CACurrentMediaTime() - lastDirectTouchTime) < 0.12 { return }
        downScreenPt = NSEvent.mouseLocation
        lastScreenPt = downScreenPt
        moved = false
    }

    override func mouseDragged(with event: NSEvent) {
        if (CACurrentMediaTime() - lastDirectTouchTime) < 0.12 { return }
        let cur = NSEvent.mouseLocation
        if hypot(cur.x - downScreenPt.x, cur.y - downScreenPt.y) > 7 {
            moved = true
        }
        if moved {
            onDragDelta?(NSPoint(x: cur.x - lastScreenPt.x, y: cur.y - lastScreenPt.y), false)
            lastScreenPt = cur
        }
    }

    override func mouseUp(with event: NSEvent) {
        if (CACurrentMediaTime() - lastDirectTouchTime) < 0.12 { return }
        if moved {
            onDragDelta?(.zero, true)
        } else {
            onTap?()
        }
    }
}

// -----------------------------------------------------------------------------
// Main Virtual Keyboard Controller (Shared Single Instance in ErhaiKeyboard)
// -----------------------------------------------------------------------------
@available(macOS 26.0, *)
@MainActor
final class OPDKeyboardController: ObservableObject, OPDKeyboardViewDelegate, OPDTopBarDelegate {
    private static let prefKeyTheme       = "KbdThemeMode"
    private static let prefKeyFloat       = "KbdFloatingMode"
    private static let prefKeyLandscape   = "KbdLandscapeLayoutStyle"
    private static let prefKeyCapsule     = "KbdShowEdgeCapsule"
    private static let prefKeyAutoPopup   = "KbdAutoPopupEnabled"
    private static let prefKeyDoubleTap   = "KbdDoubleTapToShowEnabled"
    private static let prefKeyExtSilence  = "KbdSilenceOnExternalKeyboard"
    private static let prefKeyCustomSlots = "KbdCustomShortcuts"
    private static let prefKeySound       = "KbdKeySoundEnabled"
    private static let prefKeyQuickType   = "KbdQuickTypeEnabled"
    private static let prefKeyQuickPath   = "KbdQuickPathEnabled"
    private static let prefKeyDictation   = "KbdSystemDictationEnabled"
    private static let prefKeyHitBias     = "KbdDynamicHitBiasEnabled"

    // Only an automatic dismissal follows focus again. Explicit minimization
    // and hiding stay in effect until the user asks to expand.
    enum Visibility { case automatic, expanded, minimized, hidden }
    @Published private(set) var visibility: Visibility = .automatic
    var isVisible: Bool { visibility == .expanded }
    var isMinimized: Bool { visibility == .minimized }
    var showsRestoreButton: Bool {
        running && (isMinimized || (visibility == .automatic && showEdgeCapsule))
            && !(silenceOnExternalKeyboard && bridge?.hasExternalHardwareKeyboard == true)
    }
    @Published private(set) var sizePercent = 100
    @Published private(set) var floatingHeightPercent = 100
    @Published private(set) var sizeLimits = KeyboardSize.Limits(width: 100, height: 100)
    @Published private(set) var sizePortrait = false
    @Published var presentationMode: OPDKeyboardPresentationMode = .docked {
        didSet {
            dismissPopover()
            if oldValue != presentationMode {
                stopSizing()
                if isVisible { keyView.resetAllInputState(sendClear: true) }
                restoreSize()
            }
            preferences.set(presentationMode.rawValue, forKey: Self.prefKeyFloat)
            let floating = (presentationMode == .floating)
            keyView.isCompactFloating = floating
            keyView.isSplitLayout = (presentationMode == .split)
            topBarView.isFloating = floating
            candidateGridView.isFloating = floating
            updateBackdrop()
            if isVisible {
                relayoutPanel()
            }
        }
    }
    @Published var landscapeLayoutStyle: OPDLandscapeLayoutStyle = .comfort {
        didSet {
            preferences.set(landscapeLayoutStyle.rawValue, forKey: Self.prefKeyLandscape)
            keyView.landscapeStyle = landscapeLayoutStyle
        }
    }
    @Published var themeMode: OPDKeyboardThemeMode = .system {
        didSet {
            preferences.set(themeMode.rawValue, forKey: Self.prefKeyTheme)
            applyEffectiveAppearance()
        }
    }
    @Published var showEdgeCapsule: Bool = false {
        didSet {
            preferences.set(showEdgeCapsule, forKey: Self.prefKeyCapsule)
            updateEdgeCapsuleVisibility()
        }
    }
    @Published var autoPopupEnabled: Bool = true {
        didSet {
            preferences.set(autoPopupEnabled, forKey: Self.prefKeyAutoPopup)
            onFocusSettingsChanged?()
        }
    }
    @Published var doubleTapToShowEnabled: Bool = true {
        didSet {
            preferences.set(doubleTapToShowEnabled, forKey: Self.prefKeyDoubleTap)
            onFocusSettingsChanged?()
        }
    }
    @Published var silenceOnExternalKeyboard: Bool = true {
        didSet {
            preferences.set(silenceOnExternalKeyboard, forKey: Self.prefKeyExtSilence)
            if running { notifyExternalKeyboardChanged(bridge?.hasExternalHardwareKeyboard == true) }
        }
    }
    @Published var keySoundEnabled: Bool = false {
        didSet {
            preferences.set(keySoundEnabled, forKey: Self.prefKeySound)
            keyView.keySoundEnabled = keySoundEnabled
        }
    }
    @Published var dictationEnabled: Bool = false {
        didSet {
            preferences.set(dictationEnabled, forKey: Self.prefKeyDictation)
            keyView.dictationEnabled = dictationEnabled
        }
    }
    @Published var quickTypeEnabled: Bool = true {
        didSet {
            preferences.set(quickTypeEnabled, forKey: Self.prefKeyQuickType)
            if !quickTypeEnabled {
                quickType.clear()
            }
        }
    }
    @Published var quickPathEnabled: Bool = false {
        didSet {
            preferences.set(quickPathEnabled, forKey: Self.prefKeyQuickPath)
            keyView.quickPathEnabled = quickPathEnabled
        }
    }
    @Published var dynamicHitBiasEnabled: Bool = false {
        didSet {
            preferences.set(dynamicHitBiasEnabled, forKey: Self.prefKeyHitBias)
            keyView.enableDynamicHitBias = dynamicHitBiasEnabled
        }
    }
    @Published var customShortcuts: [OPDCustomShortcut] = OPDCustomShortcut.defaultSlots {
        didSet {
            if let data = try? JSONEncoder().encode(customShortcuts) {
                preferences.set(data, forKey: Self.prefKeyCustomSlots)
            }
        }
    }

    let inputSources = OPDInputSourceManager()
    weak var bridge: OPDTouchBridge?
    private var caret = CGRect.zero
    func clearField(_ kind: OPDInputContextKind = .normal) {
        self.caret = .zero
        dismissPopover()
        topBarView.cancelPress()
        candidateGridView.cancelPress()
        self.keyView.resetAllInputState(sendClear: true)
        self.quickType.clear()
        self.topBarView.quickTypeCandidates = []
        self.handleCandidateSnapshot(.empty)
        self.setCandidateGridExpanded(false)
        applyContextKind(kind)
    }

    var onFocusSettingsChanged: (() -> Void)?
    var onManualDismiss: (() -> Void)?
    var onVisibilityChanged: ((Bool) -> Void)?

    private let panel: OPDNonActivatingPanel
    private let containerView: NSView
    private let canvas = NSView(frame: .zero)
    private let barHost = NSView(frame: .zero)
    private var accessStrip: InputAccessStrip?
    @Published private(set) var inputEnabled = true
    var requestInputAccess: (() -> Void)?
    var requestSystemDictation: ((NSRect) -> Void)?
    var restartForAccess: (() -> Void)?
    var recheckInputAccess: (() -> Void)? {
        didSet { keyView.recheckInputAccess = recheckInputAccess }
    }
    private let topGrip = KeyboardResizeHandle()
    private let floatingGrips = FloatingResizeEdge.allCases.map { KeyboardResizeHandle(edge: $0) }
    private let floatingDrag = FloatingKeyboardDragView()
    private let backdropView: OPDKeyboardBackdropView
    private let topBarView: OPDTopBarView
    private let keyView: OPDMultiTouchKeyView
    private let candidateGridView: OPDCandidateGridView
    private let calloutPanel: OPDNonActivatingPanel
    private let calloutOverlay: OPDKeyCalloutOverlayView
    private let quickType = OPDQuickTypeEngine()
    private let splitPanels = ErhaiSplitPanels()
    private var barFrame = CGRect.zero
    private(set) var running = false
    var canPresent: () -> Bool = { true }
    #if ERHAI_SIMULATED
    var previewText: ((String) -> Void)?
    var previewGlobe: (() -> Void)?
    var previewAction: ((String) -> Void)?
    var previewCandidate: ((OPDIMEMessage) -> Void)?

    func setPreviewSource(chinese: Bool) {
        clearPreviewInput()
        keyView.isChineseActive = chinese
        keyView.currentSourceName = chinese ? "拼音" : "ABC"
        topBarView.isChineseActive = chinese
    }

    func setPreviewCaps(_ on: Bool) { keyView.isCapsLockOn = on }

    func clearPreviewInput() {
        keyView.resetAllInputState(sendClear: true)
        quickType.clear()
        topBarView.quickTypeCandidates = []
        handleCandidateSnapshot(.empty)
    }

    func showPreviewCandidates(_ snapshot: OPDCandidateSnapshot) {
        handleCandidateSnapshot(snapshot)
    }
    #endif
    private var isCandidateGridExpanded: Bool = false
    private var undoHighlightWork: DispatchWorkItem?
    private var popoverPanel: OPDNonActivatingPanel?
    private var popoverGlobalMonitor: Any?
    private var variantsPanel: OPDNonActivatingPanel?
    private var edgeCapsulePanel: OPDNonActivatingPanel?
    private var edgeCapsuleHost: NSHostingView<OPDEdgeCapsuleView>?

    private var floatingOrigin: NSPoint?
    private var pinchStart: KeyboardSize.Start?
    private var customCapsuleOrigin: NSPoint?
    private var effectiveDark: Bool = true
    private var lastAppliedDark: Bool?
    private var lastBackdropDark: Bool?
    private var lastBackdropFloating: Bool?
    private var lastBackdropRadius: CGFloat = -1
    private var lastBackdropSplit: Bool?
    private var didWarmUp: Bool = false
    private var visibilityGeneration: UInt64 = 0
    private var observers: [NSObjectProtocol] = []
    private var dncObservers: [NSObjectProtocol] = []

    var isTypingRecently: Bool { keyView.isTypingRecently }
    var isComposing: Bool { topBarView.candidateState.isComposing }

    /// Clears active Rime composition & candidate bar when the user taps outside the keyboard
    /// panel (e.g. blank area inside TextEdit) without changing the focused AXTextArea.
    func clearCompositionOnExternalTap() {
        guard topBarView.candidateState.isComposing || !topBarView.candidateState.candidates.isEmpty else { return }
        handleCandidateSnapshot(.empty)
        setCandidateGridExpanded(false)
    }

    private static var keyboardBaseLevel: NSWindow.Level {
        .floating
    }

    private let preferences: UserDefaults

    init(bridge: OPDTouchBridge, preferences: UserDefaults = .standard) {
        self.bridge = bridge
        self.preferences = preferences

        let baseLevel = Self.keyboardBaseLevel
        let initRect = NSRect(x: 0, y: 0, width: 656, height: 300)
        panel = OPDNonActivatingPanel(
            contentRect: initRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.level = baseLevel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        backdropView = OPDKeyboardBackdropView(frame: initRect)

        topBarView = OPDTopBarView(frame: .zero)
        keyView = OPDMultiTouchKeyView(frame: initRect)
        candidateGridView = OPDCandidateGridView(frame: .zero)
        candidateGridView.isHidden = true

        let container = NSView(frame: initRect)
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.clear.cgColor
        containerView = container
        container.addSubview(canvas)
        canvas.addSubview(backdropView)
        canvas.addSubview(barHost)
        barHost.addSubview(topBarView)
        barHost.addSubview(topGrip)
        canvas.addSubview(keyView)
        canvas.addSubview(candidateGridView)
        canvas.addSubview(floatingDrag)
        for grip in floatingGrips { canvas.addSubview(grip) }
        panel.contentView = container

        // Pre-warmed fixed-frame Key Callout overlay panel (ignoresMouseEvents, 0 backing store on root,
        // repositioned ONLY when keyboard panel shows/resizes/drags — ZERO _windowMoved IPC per tap!)
        let calloutRect = NSRect(x: 0, y: 0, width: initRect.width, height: initRect.height + 28)
        calloutPanel = OPDNonActivatingPanel(
            contentRect: calloutRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        calloutPanel.isOpaque = false
        calloutPanel.backgroundColor = .clear
        calloutPanel.hasShadow = false
        calloutPanel.ignoresMouseEvents = true
        calloutPanel.level = NSWindow.Level(rawValue: baseLevel.rawValue + 2)
        calloutPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        calloutOverlay = OPDKeyCalloutOverlayView(frame: calloutRect)
        calloutOverlay.autoresizingMask = [.width, .height]
        calloutPanel.contentView = calloutOverlay

        topGrip.keyboard = self
        for grip in floatingGrips { grip.keyboard = self }
        floatingDrag.keyboard = self
        floatingDrag.canDrag = { [weak self] point in self?.isFloatingDragArea(point) == true }
        loadPreferences()
        restoreSize()
        let floating = (presentationMode == .floating)
        keyView.bridge = bridge
        keyView.delegate = self
        keyView.installPinch(on: topBarView)
        keyView.installPinch(on: candidateGridView)
        keyView.isCompactFloating = floating
        keyView.isSplitLayout = (presentationMode == .split)
        keyView.landscapeStyle = landscapeLayoutStyle
        keyView.keySoundEnabled = keySoundEnabled
        keyView.quickPathEnabled = quickPathEnabled
        keyView.enableDynamicHitBias = dynamicHitBiasEnabled
        topBarView.delegate = self
        topBarView.isFloating = floating
        candidateGridView.delegate = self
        candidateGridView.isFloating = floating
        layoutContainerSubviews(in: container.bounds.size)
        applyEffectiveAppearance(force: true)
    }

    private func layoutContainerSubviews(in size: NSSize) {
        let floating = presentationMode == .floating
        let display = displayFrames
        // Reflow the longer axis so stretching a keyboard never stretches its glyphs.
        // Uniform zoom reuses the same keyplane and the same hit coordinates.
        var logical = size
        if floating {
            let base = ErhaiDisplay.frame(mode: .floating, screen: display.screen, visible: display.visible).size
            let zoom = CGFloat(min(sizePercent, floatingHeightPercent))
            logical = CGSize(width: (base.width * CGFloat(sizePercent) / zoom).rounded(),
                             height: (base.height * CGFloat(floatingHeightPercent) / zoom).rounded())
        }
        canvas.frame = CGRect(origin: .zero, size: size)
        canvas.bounds = CGRect(origin: .zero, size: logical)
        if floating {
            keyView.needsDisplay = true
            topBarView.needsDisplay = true
        }
        let content = ErhaiDisplay.content(in: logical, floating: floating)
        backdropView.frame = canvas.bounds
        barFrame = CGRect(x: 0, y: content.bar.minY, width: logical.width,
                          height: logical.height - content.bar.minY)
        if barHost.superview === canvas { barHost.frame = barFrame }
        topBarView.frame = content.bar.offsetBy(dx: 0, dy: -barFrame.minY)
        accessStrip?.frame = topBarView.frame
        topGrip.isHidden = floating
        if !floating { topGrip.frame = content.grip.offsetBy(dx: 0, dy: -barFrame.minY) }
        floatingDrag.frame = canvas.bounds
        floatingDrag.isHidden = !floating
        for grip in floatingGrips {
            grip.isHidden = !floating
            if floating, let edge = grip.edge { grip.frame = edge.frame(in: logical) }
        }
        keyView.frame = content.keys
        var grid = content.keys
        if floating {
            grid.origin.y = content.grip.maxY
            grid.size.height = content.keys.maxY - grid.minY
        }
        candidateGridView.frame = grid
    }

    private func syncCalloutPanelFrame(for panelFrame: NSRect) {
        let scr = ErhaiDisplay.screen
        let sf = scr?.frame ?? NSRect(x: 0, y: 0, width: 672, height: 1008)
        let extraTop: CGFloat = 28.0
        let x = round(max(sf.minX, panelFrame.minX - 12.0))
        let maxX = round(min(sf.maxX, panelFrame.maxX + 12.0))
        let w = max(64.0, maxX - x)
        let y = round(panelFrame.minY)
        let maxY = round(min(sf.maxY, panelFrame.maxY + extraTop))
        let h = max(64.0, maxY - y)
        let target = NSRect(x: x, y: y, width: w, height: h)
        if calloutPanel.frame != target {
            calloutPanel.setFrame(target, display: false)
        }
    }

    private func isFloatingDragArea(_ point: CGPoint) -> Bool {
        if let accessStrip, accessStrip.isOverButton(accessStrip.convert(point, from: canvas)) { return false }
        if !topBarView.isHidden && topBarView.isControl(at: topBarView.convert(point, from: canvas)) { return false }
        if !candidateGridView.isHidden && candidateGridView.frame.contains(point) { return false }
        let local = keyView.convert(point, from: canvas)
        return !keyView.cells.contains { $0.spec.role != .spacer && $0.frame.contains(local) }
    }

    func start() {
        guard !running else { return }
        running = true
        quickType.onCandidatesUpdated = { [weak self] cands in
            guard let self else { return }
            self.topBarView.quickTypeCandidates = (self.isVisible && !self.secureContext && !self.keyView.isChineseActive) ? cands : []
        }
        #if !ERHAI_SIMULATED
        inputSources.onChange = { [weak self] in
            guard let self, self.running else { return }
            self.keyView.currentSourceName = self.inputSources.currentSourceName
            self.keyView.isChineseActive = self.inputSources.isChineseActive
            self.keyView.isCapsLockOn = self.inputSources.isCapsLockOn
            self.topBarView.isChineseActive = self.inputSources.isChineseActive
            if self.inputSources.isChineseActive { self.quickType.clear() }
            if !self.inputSources.isErhaiPinyinActive {
                self.handleCandidateSnapshot(.empty)
            }
        }
        inputSources.start()
        keyView.currentSourceName = inputSources.currentSourceName
        keyView.isChineseActive = inputSources.isChineseActive
        keyView.isCapsLockOn = inputSources.isCapsLockOn
        topBarView.isChineseActive = inputSources.isChineseActive

        #endif

        // Screen rotation / HiDPI scale change listener
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.displayChanged()
                self.repositionEdgeCapsule()
            }
        })

        // System Light / Dark appearance change listener
        let dnc = DistributedNotificationCenter.default()
        dncObservers.append(dnc.addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.applyEffectiveAppearance()
            }
        })

        updateEdgeCapsuleVisibility()
        warmUpPanelIfNeeded()
    }

    /// Pre-size the panel and fill the symbol cache without ordering a window onscreen.
    private func warmUpPanelIfNeeded() {
        guard !didWarmUp else { return }
        didWarmUp = true
        restoreSize()
        let target = computeTargetFrame()
        if panel.frame != target {
            panel.setFrame(target, display: false)
        }
        layoutContainerSubviews(in: target.size)
        keyView.syncAllLayersNow()
        keyView.warmUpSymbols()
    }

    func stop() {
        let previous = visibility
        running = false
        caret = .zero
        hide(animated: false, manual: false)
        if previous == .minimized || previous == .hidden { visibility = previous }
        undoHighlightWork?.cancel()
        undoHighlightWork = nil
        quickType.clear()
        inputSources.stop()
        for o in observers { NotificationCenter.default.removeObserver(o) }
        observers.removeAll()
        for o in dncObservers { DistributedNotificationCenter.default().removeObserver(o) }
        dncObservers.removeAll()
        edgeCapsulePanel?.orderOut(nil)
        edgeCapsulePanel = nil
    }

    private func loadPreferences() {
        let ud = preferences
        if ud.object(forKey: Self.prefKeyTheme) != nil {
            themeMode = OPDKeyboardThemeMode(rawValue: ud.integer(forKey: Self.prefKeyTheme)) ?? .system
        }
        if ud.object(forKey: Self.prefKeyFloat) != nil {
            presentationMode = OPDKeyboardPresentationMode(rawValue: ud.integer(forKey: Self.prefKeyFloat)) ?? .docked
        }
        if ud.object(forKey: Self.prefKeyLandscape) != nil {
            landscapeLayoutStyle = OPDLandscapeLayoutStyle(rawValue: ud.integer(forKey: Self.prefKeyLandscape)) ?? .comfort
        }
        if ud.object(forKey: Self.prefKeyCapsule) != nil {
            showEdgeCapsule = ud.bool(forKey: Self.prefKeyCapsule)
        }
        if ud.object(forKey: Self.prefKeyAutoPopup) != nil {
            autoPopupEnabled = ud.bool(forKey: Self.prefKeyAutoPopup)
        }
        if ud.object(forKey: Self.prefKeyDoubleTap) != nil {
            doubleTapToShowEnabled = ud.bool(forKey: Self.prefKeyDoubleTap)
        }
        if ud.object(forKey: Self.prefKeyExtSilence) != nil {
            silenceOnExternalKeyboard = ud.bool(forKey: Self.prefKeyExtSilence)
        }
        if ud.object(forKey: Self.prefKeySound) != nil {
            keySoundEnabled = ud.bool(forKey: Self.prefKeySound)
        }
        dictationEnabled = ud.object(forKey: Self.prefKeyDictation) as? Bool ?? true
        if ud.object(forKey: Self.prefKeyQuickType) != nil {
            quickTypeEnabled = ud.bool(forKey: Self.prefKeyQuickType)
        }
        if ud.object(forKey: Self.prefKeyQuickPath) != nil {
            quickPathEnabled = ud.bool(forKey: Self.prefKeyQuickPath)
        }
        if ud.object(forKey: Self.prefKeyHitBias) != nil {
            dynamicHitBiasEnabled = ud.bool(forKey: Self.prefKeyHitBias)
        }
        if let data = ud.data(forKey: Self.prefKeyCustomSlots),
           let decoded = try? JSONDecoder().decode([OPDCustomShortcut].self, from: data),
           decoded.count == 3, decoded.allSatisfy(OPDCustomShortcut.presets.contains) {
            customShortcuts = decoded
        }
    }

    func setInputEnabled(_ enabled: Bool) {
        guard inputEnabled != enabled else { return }
        inputEnabled = enabled
        keyView.inputEnabled = enabled
        topBarView.isHidden = !enabled
        accessStrip?.removeFromSuperview()
        accessStrip = nil
        guard !enabled else { return }
        keyView.resetAllInputState(sendClear: true)
        quickType.clear()
        handleCandidateSnapshot(.empty)
        setCandidateGridExpanded(false)
        let strip = InputAccessStrip(request: { [weak self] in self?.requestInputAccess?() },
                                     restart: { [weak self] in self?.restartForAccess?() })
        strip.frame = topBarView.frame
        barHost.addSubview(strip)
        accessStrip = strip
    }

    func toggle() {
        if isVisible { minimize() }
        else { show(animated: true) }
    }

    func show(animated: Bool = true, field: CGRect? = nil) {
        guard running, canPresent(), bridge?.hidConnected == true else { return }
        if let field { caret = field }
        if field != nil && (isMinimized || visibility == .hidden) { return }
        guard !silenceOnExternalKeyboard || bridge?.hasExternalHardwareKeyboard != true else { return }
        visibilityGeneration &+= 1
        dismissPopover()
        applyEffectiveAppearance()
        // Instant CapsLock flag sync without blocking on full Carbon TIS list IPC
        #if !ERHAI_SIMULATED
        keyView.isCapsLockOn = CGEventSource.flagsState(.hidSystemState).contains(.maskAlphaShift)
        #endif

        applyContextKind(.normal)
        setCandidateGridExpanded(false)

        // Update orientation flag before computing frame
        restoreSize()
        let (sf, vf) = displayFrames

        let ff = caret == .zero ? CGRect.zero : caret.insetBy(dx: -1, dy: -1)

        // Floating mode: automatically place the floating keyboard in an unobstructed quadrant
        // without moving or resizing the active application window.
        if presentationMode == .floating && !isMinimized && !ff.isEmpty {
            let floatSize = ErhaiDisplay.frame(mode: .floating, screen: sf, visible: vf, percent: sizePercent,
                                               heightPercent: floatingHeightPercent).size
            floatingOrigin = OPDViewportAvoidancePlanner.planFloatingOrigin(
                focusedFrame: ff,
                floatingSize: floatSize,
                visibleScreenFrame: vf
            )
        }

        // Only predict from characters typed on this keyboard. Do not
        // read the entire document from another process through AXValue.
        quickType.clear()

        let target = computeTargetFrame()
        let frameChanged = (panel.frame != target)
        if frameChanged {
            panel.setFrame(target, display: false)
        }
        layoutContainerSubviews(in: target.size)
        panel.ignoresMouseEvents = false

        if !isVisible {
            visibility = .expanded
            updateEdgeCapsuleVisibility()
            onVisibilityChanged?(true)

            if animated {
                containerView.layer?.removeAllAnimations()
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                containerView.layer?.transform = CATransform3DMakeTranslation(0, -26, 0)
                CATransaction.commit()

                panel.alphaValue = 0.02
                panel.orderFrontRegardless()

                // Pure GPU-composited iPadOS 27.0 critically-damped spring slide-up + fade (curve 7 feel)
                let slide = CASpringAnimation(keyPath: "transform")
                slide.mass = 1.0
                slide.stiffness = 380.0
                slide.damping = 36.0
                slide.initialVelocity = 2.0
                slide.fromValue = NSValue(caTransform3D: CATransform3DMakeTranslation(0, -28, 0))
                slide.toValue = NSValue(caTransform3D: CATransform3DIdentity)
                slide.duration = min(0.3833, slide.settlingDuration)
                containerView.layer?.transform = CATransform3DIdentity
                containerView.layer?.add(slide, forKey: "opdShowSlide")

                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.12
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    panel.animator().alphaValue = 1.0
                }
            } else {
                containerView.layer?.removeAllAnimations()
                containerView.layer?.transform = CATransform3DIdentity
                panel.alphaValue = 1.0
                panel.orderFrontRegardless()
            }

            // Position & arm the fixed-frame callout overlay once per show() (zero per-tap window-move IPC)
            calloutOverlay.hide()
            syncCalloutPanelFrame(for: target)
            if !calloutPanel.isVisible {
                calloutPanel.alphaValue = 1.0
                calloutPanel.orderFrontRegardless()
            }

            let gen = visibilityGeneration
            DispatchQueue.main.async { [weak self] in
                guard let self, self.visibilityGeneration == gen else { return }
                if self.isVisible {
                    self.keyView.resumeAudio()
                }
            }
        } else {
            panel.orderFrontRegardless()
            if frameChanged {
                relayoutPanel()
            }
        }
        updateHitWindows()
    }

    func minimize(animated: Bool = true) {
        guard isVisible else { return }
        closePanel(animated: animated, to: .minimized)
    }

    func hide(animated: Bool = true, manual: Bool = false) {
        if running && !manual && (isMinimized || visibility == .hidden) { return }
        closePanel(animated: animated, to: manual ? .hidden : .automatic)
    }

    private func closePanel(animated: Bool, to next: Visibility) {
        stopSizing()
        visibilityGeneration &+= 1
        let gen = visibilityGeneration
        topBarView.cancelPress()
        candidateGridView.cancelPress()
        dismissPopover()
        keyboardViewDidHideCallout()
        calloutPanel.orderOut(nil)
        keyboardViewDidHideVariants()
        keyView.resetAllInputState(sendClear: true)
        quickType.clear()
        setCandidateGridExpanded(false)
        handleCandidateSnapshot(.empty)
        topBarView.quickTypeCandidates = []
        if !inputSources.isSecureEventInputEnabled {
            applyContextKind(.normal)
        }
        splitPanels.hide(owner: panel, barFrame: barFrame)
        panel.ignoresMouseEvents = true

        let wasVisible = isVisible
        visibility = next
        keyView.suspendAudio()
        updateEdgeCapsuleVisibility()
        if next == .minimized || next == .hidden { onManualDismiss?() }
        guard wasVisible else {
            panel.orderOut(nil)
            return
        }
        onVisibilityChanged?(false)

        if animated {
            let slide = CABasicAnimation(keyPath: "transform")
            slide.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
            slide.toValue = NSValue(caTransform3D: CATransform3DMakeTranslation(0, -22, 0))
            slide.duration = 0.13
            slide.timingFunction = CAMediaTimingFunction(name: .easeIn)
            containerView.layer?.transform = CATransform3DMakeTranslation(0, -22, 0)
            containerView.layer?.add(slide, forKey: "opdHideSlide")

            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.13
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0.0
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.visibilityGeneration == gen, !self.isVisible else { return }
                    self.panel.orderOut(nil)
                    self.containerView.layer?.removeAllAnimations()
                    self.containerView.layer?.transform = CATransform3DIdentity
                }
            })
        } else {
            containerView.layer?.removeAllAnimations()
            containerView.layer?.transform = CATransform3DIdentity
            panel.orderOut(nil)
        }
    }

    /// True if screenPoint falls inside our keyboard panel or active popover/capsule (for AX focus filtering).
    func containsScreenPoint(_ pt: NSPoint) -> Bool {
        if isVisible {
            if presentationMode == .split && !isCandidateGridExpanded {
                if splitPanels.contains(pt) { return true }
            } else if panel.frame.contains(pt) { return true }
        }
        if let p = popoverPanel, p.isVisible && p.frame.contains(pt) { return true }
        if let c = edgeCapsulePanel, c.isVisible && c.frame.contains(pt) { return true }
        return false
    }

    var currentPanelFrame: NSRect { panel.frame }

    #if ERHAI_HEADLESS
    var testDisplay: CGRect? { didSet { displayChanged() } }
    #endif

    private var displayFrames: (screen: CGRect, visible: CGRect) {
        #if ERHAI_HEADLESS
        if let testDisplay { return (testDisplay, testDisplay) }
        #endif
        let screen = ErhaiDisplay.screen
        let frame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1696, height: 1200)
        return (frame, screen?.visibleFrame ?? frame)
    }

    private var sizeProfile: KeyboardSize { KeyboardSize(mode: presentationMode, portrait: sizePortrait) }
    var resizeStart: KeyboardSize.Start {
        .init(frame: panel.frame, percent: sizePercent,
              heightPercent: presentationMode == .floating ? floatingHeightPercent : sizePercent, limits: sizeLimits)
    }

    private func restoreSize() {
        let (screen, visible) = displayFrames
        let limits = ErhaiDisplay.limits(mode: presentationMode, screen: screen, visible: visible)
        if sizeLimits != limits { sizeLimits = limits }
        let portrait = screen.height >= screen.width
        if sizePortrait != portrait {
            sizePortrait = portrait
            floatingOrigin = nil
        }
        keyView.isPortrait = portrait
        let percent = KeyboardSize.clamp(sizeProfile.load(from: preferences), maximum: limits.width)
        if sizePercent != percent { sizePercent = percent }
        if presentationMode == .floating {
            let height = KeyboardSize.clamp(sizeProfile.loadHeight(from: preferences), maximum: limits.height)
            if floatingHeightPercent != height { floatingHeightPercent = height }
        }
    }

    private func displayChanged() {
        stopSizing()
        floatingOrigin = nil
        if isVisible { keyView.resetAllInputState(sendClear: true) }
        restoreSize()
        if isVisible { relayoutPanel() }
    }

    private func stopSizing() {
        topGrip.resetDrag()
        for grip in floatingGrips { grip.resetDrag() }
        floatingDrag.resetDrag()
        pinchStart = nil
    }

    func setSizePercent(_ proposed: Int, from initialFrame: CGRect? = nil) {
        if presentationMode == .floating {
            setFloatingSize(width: proposed, height: proposed, from: initialFrame)
            return
        }
        let percent = KeyboardSize.clamp(proposed, maximum: sizeLimits.height)
        guard percent != sizePercent else { return }
        sizePercent = percent
        preferences.set(percent, forKey: sizeProfile.preferenceKey)
        guard isVisible else { return }
        if pinchStart == nil { keyView.cancelPressesForResize() }
        dismissPopover()
        relayoutPanel()
    }

    func setFloatingSize(width: Int, height: Int, from initialFrame: CGRect? = nil, edge: FloatingResizeEdge? = nil) {
        guard presentationMode == .floating else { return }
        let width = KeyboardSize.clamp(width, maximum: sizeLimits.width)
        let height = KeyboardSize.clamp(height, maximum: sizeLimits.height)
        guard width != sizePercent || height != floatingHeightPercent else { return }
        let reference = initialFrame ?? panel.frame
        sizePercent = width
        floatingHeightPercent = height
        preferences.set(width, forKey: sizeProfile.preferenceKey)
        preferences.set(height, forKey: sizeProfile.heightPreferenceKey)
        guard isVisible else { return }
        if pinchStart == nil { keyView.cancelPressesForResize() }
        let (screen, visible) = displayFrames
        let size = ErhaiDisplay.frame(mode: .floating, screen: screen, visible: visible,
                                      percent: width, heightPercent: height).size
        floatingOrigin = edge?.origin(holding: reference, size: size)
            ?? CGPoint(x: reference.midX - size.width / 2, y: reference.midY - size.height / 2)
        dismissPopover()
        relayoutPanel()
    }

    func resetSize() { setSizePercent(100) }

    private func computeTargetFrame() -> NSRect {
        let (screen, visible) = displayFrames
        var result = ErhaiDisplay.frame(mode: presentationMode, screen: screen, visible: visible,
                                        floatingOrigin: floatingOrigin, percent: sizePercent, heightPercent: floatingHeightPercent)
        if presentationMode == .floating { floatingOrigin = result.origin }
        else if caret != .zero && result.intersects(caret.insetBy(dx: -1, dy: -1)) {
            result.origin.y = visible.maxY - result.height
        }
        return result
    }

    private func relayoutPanel() {
        let target = computeTargetFrame()
        if panel.frame != target { panel.setFrame(target, display: false) }
        layoutContainerSubviews(in: target.size)
        syncCalloutPanelFrame(for: target)
        updateHitWindows()
    }

    private func updateHitWindows() {
        if isVisible && presentationMode == .split && !isCandidateGridExpanded {
            splitPanels.show(owner: panel, view: keyView, topBar: barHost, barFrame: barFrame)
        } else {
            splitPanels.hide(owner: panel, barFrame: barFrame)
        }
    }

    private func applyEffectiveAppearance(force: Bool = false) {
        let nextDark: Bool
        switch themeMode {
        case .light:
            nextDark = false
        case .dark:
            nextDark = true
        case .system:
            let style = UserDefaults.standard.string(forKey: "AppleInterfaceStyle")
            nextDark = (style?.lowercased() == "dark")
        }
        guard force || lastAppliedDark != nextDark else { return }
        effectiveDark = nextDark
        lastAppliedDark = nextDark
        let appAppearance = NSAppearance(named: effectiveDark ? .darkAqua : .aqua)
        panel.appearance = appAppearance
        calloutPanel.appearance = appAppearance
        calloutOverlay.setDark(effectiveDark)
        keyView.isDarkAppearance = effectiveDark
        topBarView.isDarkAppearance = effectiveDark
        candidateGridView.isDarkAppearance = effectiveDark
        updateBackdrop()
        updateEdgeCapsuleAppearance()
    }

    private func updateBackdrop() {
        let radius: CGFloat = (presentationMode == .floating) ? 22 : 20
        let split = presentationMode == .split && !isCandidateGridExpanded
        let floating = (presentationMode == .floating)
        guard lastBackdropDark != effectiveDark || lastBackdropFloating != floating || lastBackdropRadius != radius || lastBackdropSplit != split else { return }
        lastBackdropDark = effectiveDark
        lastBackdropFloating = floating
        lastBackdropRadius = radius
        lastBackdropSplit = split
        backdropView.configure(isDark: effectiveDark, isFloating: floating, cornerRadius: radius, isSplit: split)
    }

    // -------------------------------------------------------------------------
    // OPDKeyboardViewDelegate
    // -------------------------------------------------------------------------
    func keyboardViewDidRequestDismiss() {
        minimize()
    }

    // Unicode, candidate selection, dictation and TIS also have paths that
    // do not pass through the HID report encoder.
    private var outputAuthorized: Bool {
        return bridge?.mayType?() == true
    }

    func keyboardViewDidRequestGlobeTap() {
        guard outputAuthorized else { return }
        dismissPopover()
        #if ERHAI_SIMULATED
        if let previewGlobe { previewGlobe(); return }
        #endif
        inputSources.cycleNextInputSource { [weak self] in
            // Secure Event Input fallback: HID Consumer 0x029D (AC Next Keyboard Layout / Globe)
            _ = self?.bridge?.sendConsumerTap(0x029D)
        }
    }

    func keyboardViewDidRequestGlobePicker(anchorRectInScreen: NSRect) {
        guard outputAuthorized else { return }
        #if ERHAI_SIMULATED
        if let previewGlobe { previewGlobe(); return }
        #endif
        inputSources.refresh()
        let items = inputSources.sources
        guard !items.isEmpty else {
            keyboardViewDidRequestGlobeTap()
            return
        }
        let view = OPDGlobePickerView(sources: items, isDark: effectiveDark) { [weak self] sid in
            guard let self, self.outputAuthorized else { return }
            if !self.inputSources.selectInputSource(id: sid) {
                _ = self.bridge?.sendConsumerTap(0x029D)
            }
            self.dismissPopover()
        }
        let h = CGFloat(items.count) * 30 + 26
        showNonActivatingPopover(rootView: view, size: NSSize(width: 196, height: h), anchorRectInScreen: anchorRectInScreen)
    }

    func keyboardViewDidRequestModeMenu(anchorRectInScreen: NSRect) {
        let view = OPDDockFloatMenuView(
            currentMode: presentationMode,
            isDark: effectiveDark,
            onChoose: { [weak self] mode in
                self?.dismissPopover()
                self?.presentationMode = mode
            },
            onDismiss: { [weak self] in
                self?.dismissPopover()
                self?.minimize()
            }
        )
        showNonActivatingPopover(rootView: view, size: NSSize(width: 178, height: 146), anchorRectInScreen: anchorRectInScreen)
    }

    func keyboardViewDidRequestEmoji() {
        dismissPopover()
        // Summon macOS native Character Viewer / Emoji Picker (Ctrl + Cmd + Space)
        let mods = OPDHidMod.ctrl | OPDHidMod.cmd
        guard !secureContext else { return }
        keyView.sendComboTap(mods: mods, usage: OPDHidKey.space)
    }

    func keyboardViewDidRequestComboDeck(anchorRectInScreen: NSRect) {
        if popoverPanel != nil {
            dismissPopover()
            return
        }
        let view = OPDComboDeckPopoverView(
            isDark: effectiveDark,
            pinned: customShortcuts,
            onFire: { [weak self] mods, usage in
                guard let self else { return }
                self.keyView.sendComboTap(mods: mods, usage: usage)
                self.dismissPopover()
            },
            onClose: { [weak self] in
                self?.dismissPopover()
            }
        )
        showNonActivatingPopover(rootView: view, size: NSSize(width: 436, height: 516), anchorRectInScreen: anchorRectInScreen)
    }

    var canDictate: Bool {
        dictationEnabled && inputEnabled && isVisible && !secureContext && canPresent() && outputAuthorized
    }

    func keyboardViewDidRequestDictation(shortcut: Bool, anchorRectInScreen: NSRect) {
        guard canDictate else { return }
        dismissPopover()
        #if ERHAI_SIMULATED && !ERHAI_HEADLESS
        previewAction?("听写仅在正式版调用系统服务")
        #else
        if shortcut {
            // A deliberate hold can also fill the system shortcut recorder by touch.
            keyView.sendComboTap(mods: OPDHidMod.ctrl | OPDHidMod.shift, usage: OPDHidKey.f12)
        } else {
            requestSystemDictation?(anchorRectInScreen)
        }
        #endif
    }

    #if !ERHAI_SIMULATED
    func showDictationHelp(at anchor: NSRect) {
        let view = VStack(alignment: .leading, spacing: 9) {
            Label("当前无法开始听写", systemImage: "mic").font(.headline)
            Text("请开启系统听写并允许屏幕键盘使用辅助功能，或使用下方的长按快捷键。")
            Text("应用没有听写菜单时，可在听写快捷键的「自定义」里长按麦克风录入组合键，以后长按即可听写。")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("打开系统键盘设置") { [weak self] in
                    self?.dismissPopover()
                    SystemDictation.openSettings()
                }
                Spacer()
                Button("关闭") { [weak self] in self?.dismissPopover() }
            }.controlSize(.large)
        }
        .padding(16)
        .frame(width: 326, height: 190)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20))
        showNonActivatingPopover(rootView: view, size: NSSize(width: 326, height: 190), anchorRectInScreen: anchor)
    }
    #endif

    func keyboardViewDidMagnify(_ phase: NSGestureRecognizer.State, factor: CGFloat) {
        guard isVisible, presentationMode == .floating else { return }
        if phase == .began { pinchStart = resizeStart }
        guard let start = pinchStart else { return }
        switch phase {
        case .began, .changed:
            let size = start.scaled(by: factor)
            setFloatingSize(width: size.width, height: size.height, from: start.frame)
        case .cancelled, .failed:
            setFloatingSize(width: start.percent, height: start.heightPercent, from: start.frame)
            pinchStart = nil
        case .ended:
            pinchStart = nil
        default: break
        }
    }

    func keyboardViewDidRequestPinchMorph(shrink: Bool) {
        if shrink && presentationMode != .floating {
            presentationMode = .floating
        } else if !shrink && presentationMode == .split {
            presentationMode = .docked
        }
    }

    func keyboardViewDidBulkDelete() {
        topBarView.highlightUndo = true
        undoHighlightWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.topBarView.highlightUndo = false
        }
        undoHighlightWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5, execute: work)
    }

    func keyboardViewDidUpdateTypedContext(_ text: String) {
        guard quickTypeEnabled, !secureContext else { return }
        let ctx = keyView.inputContextKind
        quickType.updateContext(
            text,
            isPassword: ctx == .password,
            isChinese: keyView.isChineseActive,
            isTerminal: ctx == .terminal,
            isURL: ctx == .url
        )
    }

    // MARK: - Context Sync & OPDInputMethod IPC

    var secureContext: Bool {
        keyView.inputContextKind == .password || inputSources.isSecureEventInputEnabled
    }

    private func applyContextKind(_ kind: OPDInputContextKind) {
        let effectiveKind: OPDInputContextKind = inputSources.isSecureEventInputEnabled ? .password : kind
        keyView.inputContextKind = effectiveKind
        topBarView.contextKind = effectiveKind
        if effectiveKind == .password || effectiveKind == .terminal || effectiveKind == .url {
            quickType.clear()
            topBarView.quickTypeCandidates = []
            keyView.clearOneShotModifiers()
        }
        if effectiveKind == .password {
            handleCandidateSnapshot(.empty)
            keyView.clearTypedContext()
            setCandidateGridExpanded(false)
        }
    }

    func notifyExternalKeyboardChanged(_ connected: Bool) {
        if connected && silenceOnExternalKeyboard { hide(animated: false) }
        updateEdgeCapsuleVisibility()
    }

    private func handleCandidateSnapshot(_ snap: OPDCandidateSnapshot) {
        let suppressed = secureContext || !isVisible || !inputEnabled
        let effective = suppressed ? .empty : snap
        // Update ONLY topBarView (and candidateGridView only when expanded) — 0 keyplane bitmap rebuilds!
        topBarView.candidateState = effective
        if isCandidateGridExpanded {
            candidateGridView.candidateState = effective
        }
        if !effective.isComposing && isCandidateGridExpanded {
            setCandidateGridExpanded(false)
        }
    }

    private func setCandidateGridExpanded(_ expanded: Bool) {
        guard isCandidateGridExpanded != expanded else { return }
        isCandidateGridExpanded = expanded
        updateBackdrop()
        topBarView.isGridExpanded = expanded
        candidateGridView.candidateState = expanded ? topBarView.candidateState : .empty
        candidateGridView.isHidden = !expanded
        keyView.isHidden = expanded
        if isVisible { updateHitWindows() }
    }

    // MARK: - OPDTopBarDelegate

    func topBarDidTriggerAction(_ action: OPDTopBarAction, anchorRectInScreen: NSRect) {
        switch action {
        case .combo(let mods, let usage):
            keyView.sendComboTap(mods: mods, usage: usage)
            if mods == OPDHidMod.cmd && usage == OPDHidKey.z {
                topBarView.highlightUndo = false
            }
        case .literal(let str):
            keyView.commitUnicode(str)
        case .pasteAndGo:
            keyView.sendComboTap(mods: OPDHidMod.cmd, usage: OPDHidKey.v)
            keyView.sendComboTap(mods: 0, usage: OPDHidKey.enter)
        case .clearField:
            keyView.sendComboTap(mods: OPDHidMod.cmd, usage: OPDHidKey.a)
            keyView.sendComboTap(mods: 0, usage: OPDHidKey.backspace)
            keyView.clearTypedContext()
            quickType.clear()
        case .quickType(_, let text):
            let partialCount = quickType.currentPartialWord.count
            keyView.replaceTrailingPartialWord(charsToDelete: partialCount, with: text)
            quickType.clear()
        case .openMoreMenu:
            keyboardViewDidRequestComboDeck(anchorRectInScreen: anchorRectInScreen)
        case .spacer:
            break
        }
    }

    func topBarDidSelectCandidate(index: Int, generation: UInt64) {
        guard isVisible, !secureContext, generation == topBarView.candidateState.generation,
              topBarView.candidateState.candidates.indices.contains(index) else { return }
        sendCandidateAction(.selectCandidate(index: index, generation: generation))
        if isCandidateGridExpanded {
            setCandidateGridExpanded(false)
        }
    }

    private func sendCandidateAction(_ action: OPDIMEMessage) {
        guard isVisible, !secureContext, topBarView.candidateState.isComposing, outputAuthorized else { return }
        #if ERHAI_SIMULATED
        previewCandidate?(action)
        #endif
    }

    func topBarDidTapPreeditRaw() {
        sendCandidateAction(.commitRaw(generation: topBarView.candidateState.generation))
        setCandidateGridExpanded(false)
    }

    func topBarDidToggleCandidateGrid() {
        guard topBarView.candidateState.isComposing else { return }
        setCandidateGridExpanded(!isCandidateGridExpanded)
    }

    func topBarDidRequestMoreCandidates() {
        sendCandidateAction(.pageChange(delta: 1, generation: topBarView.candidateState.generation))
    }

    func keyboardViewDidTypeUnicodeText(_ text: String) {
        guard isVisible, inputEnabled, !secureContext, canPresent(), outputAuthorized else { return }
        #if ERHAI_SIMULATED
        previewText?(text)
        #else
        guard !text.isEmpty, let src = CGEventSource(stateID: .hidSystemState) else { return }
        let units = Array(text.utf16)
        var offset = 0
        while offset < units.count {
            guard outputAuthorized else { return }
            let chunkLen = min(16, units.count - offset)
            var slice = Array(units[offset..<(offset + chunkLen)])
            if let down = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: true),
               let up = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: false) {
                down.keyboardSetUnicodeString(stringLength: chunkLen, unicodeString: &slice)
                up.keyboardSetUnicodeString(stringLength: chunkLen, unicodeString: &slice)
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
            }
            offset += chunkLen
        }
        #endif
    }

    func keyboardViewDidShowVariants(_ variants: [OPDKeyVariant], selectedIndex: Int, anchorRectInScreen: NSRect) {
        let w = CGFloat(variants.count) * 38 + 20
        let h: CGFloat = 56
        if variantsPanel == nil {
            let p = OPDNonActivatingPanel(
                contentRect: NSRect(x: 0, y: 0, width: w, height: h),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.level = NSWindow.Level(rawValue: Self.keyboardBaseLevel.rawValue + 2)
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            p.contentView = OPDVariantsBarView(frame: NSRect(x: 0, y: 0, width: w, height: h))
            variantsPanel = p
        }
        guard let vp = variantsPanel, let bar = vp.contentView as? OPDVariantsBarView else { return }
        bar.isDark = effectiveDark
        bar.variants = variants
        bar.selectedIndex = selectedIndex
        let scr = ErhaiDisplay.screen
        let sf = scr?.frame ?? NSRect(x: 0, y: 0, width: 672, height: 1008)
        let x = min(max(anchorRectInScreen.midX - w * 0.5, sf.minX + 6), sf.maxX - w - 6)
        let vf = scr?.visibleFrame ?? sf
        let above = anchorRectInScreen.maxY + 4
        let y = above + h <= vf.maxY ? above : max(vf.minY, anchorRectInScreen.minY - h - 4)
        let targetFrame = NSRect(x: round(x), y: round(y), width: w, height: h)
        if vp.frame != targetFrame {
            vp.setFrame(targetFrame, display: false)
        }
        if !vp.isVisible {
            vp.orderFrontRegardless()
        }
    }

    func keyboardViewDidHideVariants() {
        variantsPanel?.orderOut(nil)
    }

    func keyboardViewDidShowCallout(text: String, isFlick: Bool, anchorRectInScreen: NSRect) {
        guard isVisible, !text.isEmpty else {
            calloutOverlay.hide()
            return
        }
        let w = round(max(anchorRectInScreen.width + 16, 56))
        let h: CGFloat = 62
        let scr = ErhaiDisplay.screen
        let sf = scr?.frame ?? NSRect(x: 0, y: 0, width: 672, height: 1008)
        let x = round(min(max(anchorRectInScreen.midX - w * 0.5, sf.minX + 2), sf.maxX - w - 2))
        // Sit right above the pressed keycap so the enlarged glyph is clearly visible above the fingertip
        let y = round(min(anchorRectInScreen.maxY - 4, sf.maxY - h - 4))

        let pf = calloutPanel.frame
        let localRect = NSRect(
            x: round(min(max(x - pf.minX, 0), max(0, pf.width - w))),
            y: round(min(max(y - pf.minY, 0), max(0, pf.height - h))),
            width: w,
            height: h
        )
        calloutOverlay.show(text: text, isFlick: isFlick, isDark: effectiveDark, localRect: localRect)
    }

    func keyboardViewDidHideCallout() {
        // Pure GPU CALayer hide inside fixed-frame overlay (0 WindowServer window-move/alpha IPC)
        calloutOverlay.hide()
    }

    func moveFloating(from origin: CGPoint, by delta: CGPoint) {
        guard isVisible, presentationMode == .floating else { return }
        floatingOrigin = CGPoint(x: origin.x + delta.x, y: origin.y + delta.y)
        panel.setFrameOrigin(computeTargetFrame().origin)
        syncCalloutPanelFrame(for: panel.frame)
    }

    func prepareFloatingMove() {
        keyView.cancelPressesForResize()
        dismissPopover()
    }

    private func showNonActivatingPopover<V: View>(rootView: V, size: NSSize, anchorRectInScreen: NSRect) {
        dismissPopover()
        let p = OPDNonActivatingPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.appearance = NSAppearance(named: effectiveDark ? .darkAqua : .aqua)
        p.level = NSWindow.Level(rawValue: Self.keyboardBaseLevel.rawValue + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingView(rootView: rootView)
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        p.contentView = host

        let scr = ErhaiDisplay.screen
        let sf = scr?.frame ?? NSRect(x: 0, y: 0, width: 672, height: 1008)
        let x = min(max(anchorRectInScreen.midX - size.width * 0.5, sf.minX + 6), sf.maxX - size.width - 6)
        let y = min(anchorRectInScreen.maxY + 4, sf.maxY - size.height - 28)
        p.setFrame(NSRect(x: round(x), y: round(y), width: size.width, height: size.height), display: true)
        p.orderFrontRegardless()
        popoverPanel = p

        #if !ERHAI_SIMULATED
        popoverGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let pop = self.popoverPanel else { return }
                if !pop.frame.contains(NSEvent.mouseLocation) {
                    self.dismissPopover()
                }
            }
        }
        #endif
    }

    func dismissPopover() {
        if let m = popoverGlobalMonitor {
            NSEvent.removeMonitor(m)
            popoverGlobalMonitor = nil
        }
        popoverPanel?.orderOut(nil)
        popoverPanel = nil
    }

    // -------------------------------------------------------------------------
    // Manual edge capsule in an unlocked desktop session
    // Auto-hides while the keyboard panel itself is visible so it never overlaps keys.
    // -------------------------------------------------------------------------
    private func updateEdgeCapsuleVisibility() {
        if !showsRestoreButton {
            edgeCapsulePanel?.orderOut(nil)
            return
        }
        if edgeCapsulePanel == nil {
            let rect = NSRect(x: 0, y: 0, width: 72, height: 52)
            let p = OPDNonActivatingPanel(
                contentRect: rect,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.isFloatingPanel = true
            p.hidesOnDeactivate = false
            p.level = NSWindow.Level(rawValue: Self.keyboardBaseLevel.rawValue + 1)
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

            let host = NSHostingView(rootView: OPDEdgeCapsuleView(isDark: effectiveDark))
            host.sizingOptions = []
            host.frame = rect
            let drag = OPDEdgeCapsuleDragView(frame: rect)
            drag.addSubview(host)
            drag.toolTip = "展开键盘 · 拖动可移动"
            drag.setAccessibilityElement(true)
            drag.setAccessibilityRole(.button)
            drag.setAccessibilityLabel("展开键盘")
            drag.onTap = { [weak self] in
                self?.toggle()
            }
            drag.onDragDelta = { [weak self] delta, ended in
                guard let self, let cp = self.edgeCapsulePanel else { return }
                let sf = self.displayFrames.visible
                var o = cp.frame.origin
                o.x = min(max(o.x + delta.x, sf.minX + 4), sf.maxX - cp.frame.width - 4)
                o.y = min(max(o.y + delta.y, sf.minY + 4), sf.maxY - cp.frame.height - 4)
                if ended {
                    // Snap gently to nearest left/right screen edge and remember position
                    o.x = (o.x + cp.frame.width * 0.5 < sf.midX) ? (sf.minX + 6) : (sf.maxX - cp.frame.width - 6)
                    self.customCapsuleOrigin = NSPoint(x: round(o.x), y: round(o.y))
                }
                cp.setFrameOrigin(NSPoint(x: round(o.x), y: round(o.y)))
            }
            p.contentView = drag
            edgeCapsuleHost = host
            edgeCapsulePanel = p
            repositionEdgeCapsule()
        }
        updateEdgeCapsuleAppearance()
    }

    private func repositionEdgeCapsule() {
        guard let cp = edgeCapsulePanel else { return }
        let vf = displayFrames.visible
        let origin = customCapsuleOrigin ?? NSPoint(x: round(vf.maxX - cp.frame.width - 6), y: round(vf.minY + 96))
        let clampedX = min(max(origin.x, vf.minX + 4), vf.maxX - cp.frame.width - 4)
        let clampedY = min(max(origin.y, vf.minY + 4), vf.maxY - cp.frame.height - 4)
        cp.setFrameOrigin(NSPoint(x: round(clampedX), y: round(clampedY)))
    }

    private func updateEdgeCapsuleAppearance() {
        if !showsRestoreButton {
            edgeCapsulePanel?.orderOut(nil)
            return
        }
        edgeCapsulePanel?.appearance = NSAppearance(named: effectiveDark ? .darkAqua : .aqua)
        edgeCapsulePanel?.alphaValue = 1
        edgeCapsuleHost?.rootView = OPDEdgeCapsuleView(isDark: effectiveDark)
        if edgeCapsulePanel?.isVisible == false {
            edgeCapsulePanel?.orderFrontRegardless()
        }
    }
}

#if ERHAI_HEADLESS
extension OPDKeyboardController {
    var testRestoreButton: OPDEdgeCapsuleDragView? { edgeCapsulePanel?.contentView as? OPDEdgeCapsuleDragView }
    var testAccessStrip: NSView? { accessStrip }
    var testKeys: OPDMultiTouchKeyView { keyView }
    var testCanvas: NSView { canvas }
    var testRenderView: NSView {
        // Rejoin the split toolbar for a single offscreen bitmap.
        splitPanels.hide(owner: panel, barFrame: barFrame)
        return containerView
    }
    var testTopGrip: KeyboardResizeHandle { topGrip }
    var testCornerGrip: KeyboardResizeHandle { floatingGrips.first { $0.edge == .bottomRight }! }
    var testFloatingGrips: [KeyboardResizeHandle] { floatingGrips }
    var testFloatingDrag: FloatingKeyboardDragView { floatingDrag }
    var testBar: OPDTopBarView { topBarView }
    var testGrid: OPDCandidateGridView { candidateGridView }
    var testVariantsFrame: NSRect? { variantsPanel?.frame }
    var testPanel: NSPanel { panel }
    var testSplitBackdrop: Bool { lastBackdropSplit == true }
}
#endif

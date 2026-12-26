// SPDX-License-Identifier: BSD-2-Clause-Patent
import AppKit

/// Rebuild when the user opens the menu, so changes made by a grip, a
/// gesture or the settings panel are reflected without polling.
@MainActor
final class KeyboardStatusMenu: NSObject {
    let keyboard: OPDKeyboardController
    var openSettings: (() -> Void)?
    var retry: (() -> Void)?
    var quit: (() -> Void)?
    var changed: (() -> Void)?

    init(keyboard: OPDKeyboardController) { self.keyboard = keyboard }

    var summary: String {
        let state = keyboard.isVisible ? "已展开" : (keyboard.showsRestoreButton ? "已缩小" : "已隐藏")
        let size = keyboard.presentationMode == .floating && keyboard.sizePercent != keyboard.floatingHeightPercent
            ? "宽 \(keyboard.sizePercent)% · 高 \(keyboard.floatingHeightPercent)%"
            : "\(keyboard.sizePercent)%"
        return "\(state) · \(keyboard.presentationMode.label) · \(size)"
    }

    func populate(_ menu: NSMenu, status: String?, canRetry: Bool) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        let available = keyboard.running && status == nil
        menu.addItem(withTitle: status ?? summary, action: nil, keyEquivalent: "").isEnabled = false

        @discardableResult
        func item(_ title: String, _ symbol: String, _ action: Selector, key: String = "",
                  enabled: Bool = true) -> NSMenuItem {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            entry.target = self
            entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            entry.isEnabled = enabled
            return entry
        }
        if !keyboard.inputEnabled {
            item("允许键盘输入…", "lock.open", #selector(authorize))
        }
        if keyboard.restartForAccess != nil {
            item("重启键盘并刷新授权", "arrow.clockwise", #selector(restartForAccess))
        }
        if canRetry { item("重新连接虚拟键盘", "arrow.clockwise", #selector(reconnect)) }
        menu.addItem(.separator())
        item(keyboard.isVisible ? "缩小为悬浮按钮" : "展开键盘",
             keyboard.isVisible ? "keyboard.chevron.compact.down" : "keyboard",
             #selector(toggle), enabled: available)
        if keyboard.isVisible || keyboard.showsRestoreButton {
            item("完全隐藏", "eye.slash", #selector(hide), enabled: available)
        }
        menu.addItem(.separator())
        for mode in OPDKeyboardPresentationMode.allCases {
            let entry = item(mode.label, mode.symbol, #selector(setMode(_:)), enabled: available)
            entry.tag = mode.rawValue
            entry.state = keyboard.presentationMode == mode ? .on : .off
        }
        menu.addItem(.separator())
        let height = keyboard.presentationMode == .floating ? keyboard.floatingHeightPercent : keyboard.sizePercent
        item("缩小 10%", "minus.magnifyingglass", #selector(smaller),
             enabled: available && max(keyboard.sizePercent, height) > KeyboardSize.minimum)
        item("放大 10%", "plus.magnifyingglass", #selector(larger),
             enabled: available && (keyboard.sizePercent < keyboard.sizeLimits.width || height < keyboard.sizeLimits.height))
        item("恢复默认大小", "arrow.counterclockwise", #selector(reset),
             enabled: available && (keyboard.sizePercent != 100 || height != 100))
        menu.addItem(.separator())
        let automatic = item("进入输入框时自动展开", "text.cursor", #selector(autoShow))
        automatic.state = keyboard.autoPopupEnabled ? .on : .off
        item("键盘设置…", "gearshape", #selector(settings), key: ",")
        menu.addItem(.separator())
        item("退出虚拟键盘", "power", #selector(terminate), key: "q")
    }

    @objc private func toggle() { keyboard.toggle(); changed?() }
    @objc private func hide() { keyboard.hide(manual: true); changed?() }
    @objc private func setMode(_ sender: NSMenuItem) {
        guard let mode = OPDKeyboardPresentationMode(rawValue: sender.tag) else { return }
        keyboard.presentationMode = mode
        if !keyboard.isVisible { keyboard.show() }
        changed?()
    }
    private func resize(by step: Int) {
        if !keyboard.isVisible { keyboard.show() }
        if keyboard.presentationMode == .floating {
            keyboard.setFloatingSize(width: keyboard.sizePercent + step, height: keyboard.floatingHeightPercent + step)
        } else {
            keyboard.setSizePercent(keyboard.sizePercent + step)
        }
        changed?()
    }
    @objc private func smaller() { resize(by: -10) }
    @objc private func larger() { resize(by: 10) }
    @objc private func reset() {
        if !keyboard.isVisible { keyboard.show() }
        keyboard.resetSize()
        changed?()
    }
    @objc private func autoShow() { keyboard.autoPopupEnabled.toggle() }
    @objc private func authorize() { keyboard.requestInputAccess?() }
    @objc private func restartForAccess() { keyboard.restartForAccess?() }
    @objc private func reconnect() { retry?() }
    @objc private func settings() { openSettings?() }
    @objc private func terminate() { quit?() }
}

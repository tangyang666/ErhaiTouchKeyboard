// SPDX-License-Identifier: BSD-2-Clause-Patent
import AppKit
import ApplicationServices

/// Invoke the front app's Edit menu without taking focus or capturing audio.
@MainActor final class SystemDictation {
    private var pending = false

    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    #if !ERHAI_SIMULATED
    func request(from keyboard: OPDKeyboardController, anchor: NSRect) {
        guard !pending, keyboard.canDictate else { return }
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, pid != getpid() else {
            keyboard.showDictationHelp(at: anchor)
            return
        }
        pending = true
        // Menu enumeration can call into a slow or unresponsive application.
        DispatchQueue.global(qos: .userInitiated).async { [weak self, weak keyboard] in
            let command = Self.command(for: pid)
            DispatchQueue.main.async { [weak self, weak keyboard] in
                guard let self else { return }
                self.pending = false
                guard let keyboard, keyboard.canDictate,
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                guard let command, AXUIElementPerformAction(command, kAXPressAction as CFString) == .success else {
                    keyboard.showDictationHelp(at: anchor)
                    return
                }
            }
        }
    }
    #endif

    nonisolated static func command(for pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        guard let bar = attribute(app, kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID(),
              let edit = children(bar as! AXUIElement).first(where: {
                  ["编辑", "編輯", "Edit"].contains(attribute($0, kAXTitleAttribute) as? String ?? "")
              }),
              let menu = children(edit).first else { return nil }
        // AppKit supplies a stable identifier. Some app menus expose only the title.
        for item in children(menu).reversed() {
            let identifier = attribute(item, kAXIdentifierAttribute) as? String
            if identifier != "startDictation:" && identifier != "stopDictation:" {
                guard let title = attribute(item, kAXTitleAttribute) as? String,
                      isDictationTitle(title) else { continue }
            }
            if attribute(item, kAXEnabledAttribute) as? Bool == true { return item }
        }
        return nil
    }

    private nonisolated static func isDictationTitle(_ title: String) -> Bool {
        let name = title.trimmingCharacters(in: CharacterSet(charactersIn: "…. "))
        return ["开始听写", "停止听写", "结束听写", "開始聽寫", "停止聽寫", "結束聽寫",
                "Start Dictation", "Stop Dictation"].contains(name)
    }

    private nonisolated static func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    private nonisolated static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        AXUIElementSetMessagingTimeout(element, 0.12)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }
}

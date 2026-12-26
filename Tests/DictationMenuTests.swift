// SPDX-License-Identifier: BSD-2-Clause-Patent
import AppKit
import ApplicationServices

@MainActor private final class DictationMenuTarget: NSObject {
    var presses = 0
    @objc func record(_ sender: NSMenuItem) { presses += 1 }
}

@MainActor
func testDictationMenu() {
    // Own menu and a harmless local target only. Never call the real listening service.
    let old = NSApp.mainMenu
    defer { NSApp.mainMenu = old }
    let bar = NSMenu()
    let appItem = bar.addItem(withTitle: "Test", action: nil, keyEquivalent: "")
    appItem.submenu = NSMenu(title: "Test")
    let edit = NSMenu(title: "编辑")
    edit.autoenablesItems = false
    bar.addItem(withTitle: edit.title, action: nil, keyEquivalent: "").submenu = edit
    let target = DictationMenuTarget()
    let action = edit.addItem(withTitle: "开始听写…", action: #selector(DictationMenuTarget.record(_:)), keyEquivalent: "")
    action.target = target
    action.identifier = NSUserInterfaceItemIdentifier("fixture")
    edit.addItem(withTitle: "打开听写设置", action: nil, keyEquivalent: "")
    NSApp.mainMenu = bar
    NSApp.finishLaunching()
    func findCommand() -> AXUIElement? { SystemDictation.command(for: getpid()) }
    guard let command = findCommand() else { fatalError("Missing local Edit > Dictation menu item") }
    var id: CFTypeRef?
    guard AXUIElementCopyAttributeValue(command, kAXIdentifierAttribute as CFString, &id) == .success,
          id as? String == "fixture" else { fatalError("Unexpected menu target") }
    assertThat(AXUIElementPerformAction(command, kAXPressAction as CFString) == .success, "AXPress failed")
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.06))
    assertThat(target.presses == 1, "Local dictation menu action did not run exactly once")
    action.isEnabled = false
    assertThat(findCommand() == nil, "Disabled item should not be selected")
    action.isEnabled = true
    action.title = "打开听写设置"
    assertThat(findCommand() == nil, "Fuzzy title match could click an unrelated command")
    action.title = "Stop Dictation"
    assertThat(findCommand() != nil, "Missing stop action")
    action.title = "Localized"
    action.identifier = NSUserInterfaceItemIdentifier("startDictation:")
    assertThat(findCommand() != nil, "AppKit identifier did not resolve")
    print("PASS dictation: local AX menu, exact title and identifier, disabled item, one action, no audio")
}

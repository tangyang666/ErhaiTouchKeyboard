// SPDX-License-Identifier: BSD-2-Clause-Patent
import AppKit

#if !ERHAI_HEADLESS || !ERHAI_SIMULATED
#error("Use the offscreen Swift panel and the provider's recording report transport.")
#endif

@MainActor
func testGlassDesktop() {
    let sink = ReportRecorder()
    let desktop = GlassDesktop(bridge: sink.bridge, preferences: TestDefaults())
    let panel = desktop.keyboard, bridge = sink.bridge
    let display = CGRect(x: 0, y: 0, width: 1696, height: 1200)
    panel.testDisplay = display
    panel.quickTypeEnabled = false
    panel.showEdgeCapsule = false
    assertThat(bridge.start(), "Virtual keyboard start")
    defer { panel.stop(); bridge.stop() }
    bridge.onExternalKeyboardChanged = { [weak desktop] _ in desktop?.reconcile() }
    func enter(y: CGFloat = 900) {
        desktop.focus(.changing, .zero)
        desktop.focus(.field, CGRect(x: 80, y: y, width: 0, height: 22))
    }
    func blocked(_ message: String) {
        enter()
        panel.show(animated: false)
        assertThat(!panel.running && !panel.isVisible && !panel.showsRestoreButton && panel.testRestoreButton == nil, message)
        assertThat(bridge.hidConnected && !bridge.sendConsumerTap(1)
                   && !bridge.sendKeyStateMods(8, keys: nil, count: 0), message)
    }
    blocked("Login must stay native")
    desktop.session = DesktopSession(loggedIn: true, onConsole: true, locked: false)
    enter(y: 60)
    assertThat(panel.isVisible && panel.testPanel.frame.maxY == display.maxY, "Zero width caret covered")
    enter()
    assertThat(panel.testPanel.frame.minY == 6, "Dock failed to return to bottom")
    assertThat(panel.canDictate, "Missing dictation")
    let previous = desktop.dictation
    let keys = panel.testKeys
    keys.sendComboTap(mods: 8, usage: 4)
    for _ in 0..<20 { keys.sendComboTap(mods: 0, usage: 5) }
    desktop.focus(.changing, .zero)
    assertThat(desktop.dictation !== previous && !panel.canDictate, "Pending menu or tap leaked across fields")
    assertThat(!bridge.sendConsumerTap(1), "Consumer report during handoff")
    let count = sink.reports.count
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.08))
    assertThat(sink.reports.count == count && sink.sentReports.last?.mods == 0 &&
               sink.sentReports.last?.keys.isEmpty == true && !sink.emittedUsages().contains(5), "Stale queued key")
    desktop.focus(.field, .zero)
    panel.keyboardViewDidRequestDictation(shortcut: true, anchorRectInScreen: .zero)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.06))
    assertThat(sink.sentReports.contains { $0.mods == 3 && $0.keys == [0x45] }, "Ctrl Shift F12")
    let bar = panel.testBar
    bar.syncLayerNow()
    guard let paste = bar.debugItemSnapshots().first(where: { $0.id == "tb_paste" }) else { fatalError("Paste") }
    let at = CGPoint(x: paste.frame.midX, y: paste.frame.midY)
    bar.beginTestPress(at)
    enter()
    bar.endTestPress(at)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
    assertThat(!sink.emittedUsages().contains(OPDHidKey.v), "Previous field pasted on release")
    bar.beginTestPress(at)
    bar.endTestPress(at)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
    assertThat(sink.emittedUsages().filter { $0 == OPDHidKey.v }.count == 1, "Fresh paste lost")
    keys.syncAllLayersNow()
    guard let letter = keys.cells.first(where: { $0.spec.id == "f" }) else { fatalError("F") }
    let point = CGPoint(x: letter.frame.midX, y: letter.frame.midY)
    keys.injectSyntheticTouchDown(id: 10, point: point)
    desktop.focus(.changing, .zero)
    keys.injectSyntheticTouchDown(id: 11, point: point)
    for _ in 0..<8 { keys.sendComboTap(mods: 0, usage: 6) }
    desktop.focus(.field, .zero)
    keys.injectSyntheticTouchMove(id: 10, point: point)
    keys.injectSyntheticTouchUp(id: 10)
    keys.injectSyntheticTouchUp(id: 11)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
    assertThat(!sink.emittedUsages().contains(9) && !sink.emittedUsages().contains(6), "Orphaned touch after IMK handoff")
    keys.injectSyntheticTouchDown(id: 10, point: point)
    keys.injectSyntheticTouchUp(id: 10)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
    assertThat(sink.emittedUsages().filter { $0 == 9 }.count == 1, "Fresh touch with a recycled id lost")
    panel.landscapeLayoutStyle = .pro
    keys.rebuildLayout()
    guard let caps = keys.cells.first(where: { $0.spec.id == "caps" }) else { fatalError("Caps Lock") }
    let index = sink.reports.count
    keys.injectSyntheticTouchDown(id: 12, point: CGPoint(x: caps.frame.midX, y: caps.frame.midY))
    keys.injectSyntheticTouchUp(id: 12)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.16))
    let reports = sink.reports.dropFirst(index)
    assertThat(reports.count == 2 && reports.first?[3] == OPDHidKey.capsLock &&
               reports.last?.dropFirst().allSatisfy { $0 == 0 } == true, "Caps Lock make/break")
    let held = sink.reportTimes[index + 1] - sink.reportTimes[index]
    assertThat(held >= 0.075, "Caps Lock released below the HID threshold")
    print("PASS Caps Lock held for", Int(held * 1000), "ms")
    panel.minimize(animated: false)
    enter()
    assertThat(!panel.isVisible && panel.showsRestoreButton, "Automatic focus undid minimize")
    desktop.session.lockNotified = true
    desktop.session.sleeping = true
    blocked("Sleep while minimized")
    desktop.session.sleeping = false
    blocked("Wake before unlock")
    desktop.session.lockNotified = false
    enter()
    assertThat(panel.isMinimized && panel.showsRestoreButton, "Manual state lost on lock")
    panel.toggle()
    assertThat(panel.isVisible, "Restore")
    bridge.simulateCover(true)
    blocked("Cover")
    bridge.simulateExternalDevice(9, attached: true)
    bridge.simulateCover(false)
    blocked("External device outlasted cover")
    bridge.simulateExternalDevice(9, attached: false)
    enter()
    assertThat(panel.isVisible, "Detach did not resume")
    for flag in [\DesktopSession.otherKeyboard, \.systemKeyboard, \.sessionInactive, \.locked, \.displaySleeping] {
        desktop.session[keyPath: flag] = true
        blocked("Session veto")
        desktop.session[keyPath: flag] = false
        enter()
        assertThat(panel.isVisible && panel.running, "Session failed to resume")
    }
    panel.hide(animated: false, manual: true)
    enter()
    assertThat(!panel.isVisible && !panel.showsRestoreButton, "Manual hide lost")
    panel.toggle()
    desktop.focus(.changing, .zero)
    desktop.focus(.empty, .zero)
    assertThat(!panel.isVisible, "No field")
    panel.autoPopupEnabled = false
    enter()
    assertThat(!panel.isVisible, "Auto-popup disabled")
    panel.autoPopupEnabled = true
    assertThat(panel.isVisible, "Re-enable auto-popup")
    assertThat(NSApp.windows.allSatisfy { !$0.isVisible }, "Unexpected onscreen window")
    print("PASS Glass desktop: HID lifetime, focus handoff, shortcut, caret, lock, conflicts, hardware, restore")
}

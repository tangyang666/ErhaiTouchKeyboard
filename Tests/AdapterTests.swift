// SPDX-License-Identifier: BSD-2-Clause-Patent
import AppKit
import Foundation

@MainActor
func assertThat(_ result: @autoclosure () -> Bool, _ message: String,
                file: StaticString = #fileID, line: Int = #line) {
    if !result() { fputs("FAIL \(file):\(line) \(message)\n", stderr); exit(1) }
}

@MainActor
private func reportTests() {
    let sink = ReportRecorder()
    let bridge = sink.bridge
    bridge.mayType = { true }
    let released: [UInt8] = [1, 0, 0, 0, 0, 0, 0, 0, 0]
    assertThat(bridge.start() && sink.reports == [released], "Device must start released")
    var single: UInt8 = 6
    assertThat(bridge.sendKeyStateMods(8, keys: &single, count: 1), "Cmd+C")
    assertThat(sink.reports.last == [1, 8, 0, 6, 0, 0, 0, 0, 0], "Short array was not zero padded")
    let six: [UInt8] = [4, 9, 10, 19, 110, 52]
    assertThat(bridge.sendKeyStateMods(0x82, keys: six, count: 6), "Full report")
    assertThat(sink.reports.last == [1, 0x82, 0] + six, "Order/byte count")
    let count = sink.reports.count
    assertThat(!bridge.sendKeyStateMods(0, keys: six, count: 7), "Oversized input accepted")
    assertThat(!bridge.sendKeyStateMods(0, keys: nil, count: 1), "Missing buffer")
    assertThat(!bridge.sendConsumerTap(0) && !bridge.sendConsumerTap(1024), "Invalid usage")
    assertThat(sink.reports.count == count, "Malformed reports mutated the device")

    var composer = OPDHidStateComposer()
    composer.setHeld(mods: 8, keys: [0, 4, 4, 9, 10, 19, 110, 52, 7])
    composer.beginPulse(mods: 2, usage: 11)
    assertThat(composer.effectiveReport() == OPDHidReport(mods: 8, keys: six),
               "Seventh key changed existing chord")
    composer.endPulse()
    composer.setHeld(mods: 8, keys: [4])
    composer.beginPulse(mods: 2, usage: 4)
    assertThat(composer.effectiveReport() == OPDHidReport(mods: 8, keys: [4]), "Duplicate pulse leaked Shift")
    composer.endPulse()
    assertThat(bridge.sendConsumerTap(0x029d), "Globe")
    assertThat(sink.reports.last == [2, 0x9d, 2], "Consumer usage endian")
    assertThat(bridge.clearAllKeys(), "Clear consumer and keyboard")
    assertThat(Array(sink.reports.suffix(2)) == [released, [2, 0, 0]], "Clear reports")
    sink.reports.removeAll()
    assertThat(bridge.sendConsumerTap(0x029d), "Second tap")
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.060))
    assertThat(sink.reports == [[2, 0x9d, 2], [2, 0, 0]], "Stale consumer release")
    sink.reports.removeAll()
    let keys = OPDMultiTouchKeyView(frame: NSRect(x: 0, y: 0, width: 1100, height: 320))
    keys.bridge = bridge
    keys.isPortrait = false
    keys.rebuildLayout()
    let started = CACurrentMediaTime()
    for _ in 0..<30 { keys.sendComboTap(mods: 0, usage: 4) }
    while sink.reports.count < 60 && CACurrentMediaTime() - started < 0.70 {
        _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.005))
    }
    let elapsed = CACurrentMediaTime() - started
    assertThat(elapsed < 0.70, "30 taps exceeded 700 ms")
    print("30 taps in", Int(elapsed * 1000), "ms")
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
    assertThat(sink.reports.count == 60, "Missing or duplicated same-key edges")
    for i in 0..<30 {
        assertThat(sink.reports[i * 2] == [1, 0, 0, 4, 0, 0, 0, 0, 0] && sink.reports[i * 2 + 1] == released,
                   "Same key must return to zero")
    }
    sink.reports.removeAll()
    keys.sendComboTap(mods: 8, usage: 6)
    keys.sendComboTap(mods: 0, usage: 7)
    keys.resetAllInputState(sendClear: true)
    keys.sendComboTap(mods: 2, usage: 8)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
    assertThat(sink.reports == [[1,8,0,6,0,0,0,0,0], released, [1,2,0,8,0,0,0,0,0], released],
               "Cancelled pulse interrupted a new session")
    guard let cmd = keys.cells.first(where: { $0.spec.id == "cmd_l" }),
          let c = keys.cells.first(where: { $0.spec.id == "c" }) else { fatalError("Missing chord keys") }
    sink.reports.removeAll()
    keys.injectSyntheticTouchDown(id: 1, point: CGPoint(x: cmd.frame.midX, y: cmd.frame.midY))
    keys.injectSyntheticTouchDown(id: 2, point: CGPoint(x: c.frame.midX, y: c.frame.midY))
    keys.injectSyntheticTouchUp(id: 2)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.03))
    assertThat(sink.reports.contains([1, 8, 0, 6, 0, 0, 0, 0, 0]), "Held Cmd was lost")
    assertThat(sink.reports.last == [1,8,0,0,0,0,0,0,0], "Tap released held Cmd too early")
    keys.injectSyntheticTouchUp(id: 1, cancelled: true)
    assertThat(sink.reports.last == released, "Cancelled modifier remained held")
    let latest = sink.reports.count
    keys.injectSyntheticTouchDown(id: 4, point: CGPoint(x: c.frame.midX, y: c.frame.midY))
    keys.injectSyntheticTouchUp(id: 4, cancelled: true)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02))
    assertThat(sink.reports.count == latest, "Cancelled character emitted")

    var failures = 0
    bridge.onDeviceFailure = { failures += 1 }
    sink.failNext = true
    assertThat(!bridge.sendKeyStateMods(0, keys: &single, count: 1), "Output failure ignored")
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02))
    assertThat(!bridge.hidConnected && failures == 1, "Failed device state")
    bridge.stop()
    assertThat(bridge.start() && sink.reports.last == released, "Reopen did not release old state")
    bridge.stop()
    assertThat(!bridge.sendKeyStateMods(0, keys: &single, count: 1), "Input while suspended")
    print("PASS HID: #373 bytes, 6KRO overflow, 30 repeated taps, held modifier, cancel, consumer, failure and restart")
}

@MainActor
private func sessionTests() {
    var policy = DesktopSession()
    assertThat(!policy.allowed, "Pre-login access")
    policy.loggedIn = true
    policy.onConsole = true
    policy.locked = false
    assertThat(policy.allowed, "Unlocked session denied")
    for flag in [\DesktopSession.sleeping, \.displaySleeping, \.locked, \.lockNotified, \.sessionInactive,
                 \.systemKeyboard, \.otherKeyboard, \.deviceFailed] {
        policy[keyPath: flag] = true
        assertThat(!policy.allowed, "Invalid desktop accepted \(flag)")
        policy[keyPath: flag] = false
        assertThat(policy.allowed, "Did not resume")
    }
    policy.onConsole = false
    policy.sleeping = true
    policy.lockNotified = true
    policy.sleeping = false
    assertThat(!policy.allowed, "Wake bypassed lock")
    policy.onConsole = true
    assertThat(!policy.allowed, "User switch bypassed lock")
    policy.lockNotified = false
    assertThat(policy.allowed, "Unlock did not resume")
    let sink = ReportRecorder()
    let device = sink.bridge
    var transitions: [Bool] = []
    device.onExternalKeyboardChanged = { transitions.append($0) }
    _ = device.start()
    device.simulateCover(true)
    device.simulateExternalDevice(11, attached: true)
    device.simulateExternalDevice(12, attached: true)
    device.simulateCover(false)
    device.simulateExternalDevice(11, attached: false)
    assertThat(device.hasExternalHardwareKeyboard, "Second USB device lost")
    device.simulateExternalDevice(12, attached: false)
    device.simulateCover(true)
    device.simulateCover(false)
    assertThat(transitions == [true, false, true, false], "External state notifications \(transitions)")
    device.stop()
    func external(_ transport: String, builtIn: Bool = false, cover: Bool = false,
                  page: UInt32 = 1, usage: UInt32 = 6, letters: Bool = true) -> Bool {
        erhai_osk_is_external_keyboard(builtIn, cover ? 0x22d9 : 0x05ac, cover ? 0x3869 : 0x024f,
                                       transport, page, usage, letters)
    }
    assertThat(!external("Virtual") && !external("USB", builtIn: true), "Virtual or internal keyboard counted")
    assertThat(!external("Serial", cover: true) && !external("Bluetooth", cover: true), "Cover counted twice")
    assertThat(external("Bluetooth") && external("USB"), "Physical keyboard excluded")
    assertThat(!external("Bluetooth", page: 13, usage: 2) && !external("Bluetooth", letters: false), "Stylus blocked keyboard")
    print("PASS desktop: login/lock, wake ordering, session switch, competing keyboards, cover and USB/Bluetooth")
}

@MainActor
private func edgeTests() {
    var state = ErhaiTouchEdges()
    var bytes = [UInt8](repeating: 0, count: 49)
    bytes[0] = 1
    func edge() -> Bool { bytes.withUnsafeBufferPointer { erhai_touch_edge(&state, $0.baseAddress, $0.count) } }
    assertThat(!edge(), "Idle frame")
    bytes.replaceSubrange(43...48, with: [7,8,0xff,0x7f,0x00,0x00])
    assertThat(edge() && state.touching && state.x == 1 && state.y == 0, "Eighth contact or endianness")
    bytes.replaceSubrange(1...6, with: [7,1,5,0,0x00,0x40])
    assertThat(!edge(), "Second finger retriggered touch")
    bytes[43] = 4
    assertThat(!edge(), "First lift stopped a two-finger contact")
    bytes[1] = 15
    assertThat(edge() && !state.touching, "Palm cancellation")
    bytes[1] = 4
    assertThat(!edge(), "Double release")
    bytes[0] = 2
    bytes[1] = 7
    assertThat(!edge() && !erhai_touch_edge(&state, bytes, 5), "Wrong report ID or length")
    var detector = OPDDoubleTapDetector()
    assertThat(!detector.recordMouseDown(timestamp: 1, location: CGPoint(x: 10, y: 20), clickCount: 1), "Single tap")
    assertThat(detector.recordMouseDown(timestamp: 1.2, location: CGPoint(x: 15, y: 21), clickCount: 1), "Second tap")
    assertThat(!detector.recordMouseDown(timestamp: 1.3, location: CGPoint(x: 15, y: 21), clickCount: 1), "Third tap")
    assertThat(!detector.recordMouseDown(timestamp: 1.4, location: CGPoint(x: 800, y: 310), clickCount: 1), "Unrelated tap")
    print("PASS touch: eight-slot report, palm and lift, invalid reports, double-tap detector")
}

@MainActor
private func secureTests() {
    let sink = ReportRecorder()
    _ = sink.bridge.start()
    let view = OPDMultiTouchKeyView(frame: CGRect(x: 0, y: 0, width: 1020, height: 320))
    sink.bridge.mayType = { true }
    view.bridge = sink.bridge
    view.rebuildLayout()
    func tap(_ key: String) {
        guard let c = view.cells.first(where: { $0.spec.id == key }) else { fatalError("Missing key \(key)") }
        view.injectSyntheticTouchDown(id: 8, point: CGPoint(x: c.frame.midX, y: c.frame.midY))
        view.injectSyntheticTouchUp(id: 8)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02))
    }
    tap("a")
    assertThat(!view.currentTypedContext.isEmpty, "Control input not recorded")
    view.inputContextKind = .password
    assertThat(view.currentTypedContext.isEmpty, "Prior field retained")
    sink.reports.removeAll()
    for key in ["b", "a", "space", "space", "ret"] { tap(key) }
    assertThat(view.currentTypedContext.isEmpty, "Password characters retained")
    assertThat(sink.emittedUsages() == [5,4,44,44,40], "Secure output suppressed or autocorrected")
    view.inputContextKind = .normal
    assertThat(view.currentTypedContext.isEmpty, "Password entered prediction context")
    let sm = OPDKeyStrokeStateMachine()
    sm.setExternalContext("public")
    sm.isPasswordField = true
    sm.setExternalContext("ignored")
    sm.replaceTrailingContext(deleteCount: 1, replacement: "ignored")
    assertThat(sm.typedBuffer.isEmpty, "External context revived secure input")
    sink.bridge.stop()
    print("PASS secure: field transition, no retained characters, no prediction replacement, HID still works")
}

@main
struct AdapterTests {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        reportTests()
        sessionTests()
        edgeTests()
        secureTests()
        testPanels()
        testGlassDesktop()
        try testSizes()
        try testLayouts()
        testDictationMenu()
    }
}

// SPDX-License-Identifier: BSD-2-Clause-Patent
import AppKit

@MainActor
func testSizes() throws {
    let prefs = TestDefaults()
    let sink = ReportRecorder()
    let desk = CGRect(x: 0, y: 0, width: 1696, height: 1200)
    let upright = CGRect(x: -1200, y: 15, width: 1200, height: 1696)
    let owner = GlassDesktop(bridge: sink.bridge, preferences: prefs)
    owner.session = DesktopSession(loggedIn: true, onConsole: true, locked: false)
    let keyboard = owner.keyboard
    defer { withExtendedLifetime(owner) {} }
    assertThat(sink.bridge.start(), "Size recording transport")
    keyboard.testDisplay = desk
    keyboard.quickTypeEnabled = false
    keyboard.start()
    keyboard.show(animated: false)
    defer { keyboard.stop(); sink.bridge.stop() }
    let top = keyboard.testTopGrip
    let corner = keyboard.testCornerGrip
    let drag = keyboard.testFloatingDrag
    let keys = keyboard.testKeys
    let main = keyboard.testPanel
    let bar = keyboard.testBar
    func frame() -> CGRect { keyboard.currentPanelFrame }

    assertThat(frame().height == 402 && keyboard.sizePercent == 100 && !keyboard.sizePortrait, "Default size")
    for mode in [OPDKeyboardPresentationMode.docked, .split] {
        keyboard.presentationMode = mode
        let base = frame()
        assertThat(!top.isHidden && corner.isHidden && top.window === bar.window, "Resize strip host")
        assertThat((top.window === main) == (mode == .docked), "Grip in wrong split window")
        let grip = top.convert(top.bounds, to: nil)
        let anchor = CGPoint(x: grip.midX, y: grip.midY)
        assertThat(top.window?.contentView?.hitTest(anchor) === top, "Toolbar captured resize hit")
        let point = top.window!.convertPoint(toScreen: anchor)
        top.begin(at: point, direct: true)
        top.move(to: CGPoint(x: point.x + 27, y: point.y + base.height * 0.25), direct: true)
        assertThat(keyboard.sizePercent == 125 && frame().minY == base.minY && frame().width == base.width,
                   "Height drag changed width or origin")
        assertThat(frame().height == floor(base.height * 1.25), "Height did not update live")
        top.move(to: CGPoint(x: point.x, y: point.y - 1200), direct: true)
        assertThat(keyboard.sizePercent == 60, "Minimum drag")
        top.move(to: CGPoint(x: point.x, y: point.y + 1200), direct: true)
        assertThat(keyboard.sizePercent > 150 && frame().height == desk.height - 12 && frame().minY == 6,
                   "Maximum drag did not reach the usable height")
        top.finish(cancelled: true, direct: true)
        assertThat(frame() == base && keyboard.sizePercent == 100, "Cancelled height drag")
        keyboard.setSizePercent(mode == .docked ? 81 : 133)
    }
    keyboard.presentationMode = .floating
    assertThat(top.isHidden && !corner.isHidden && frame().size == CGSize(width: 400, height: 293), "Floating baseline")
    keyboard.moveFloating(from: frame().origin, by: CGPoint(x: -610, y: 482))
    let base = frame()
    let gap = CGPoint(x: keyboard.testCanvas.bounds.midX, y: 16)
    assertThat(main.contentView?.hitTest(keyboard.testCanvas.convert(gap, to: nil)) === drag, "Blank area does not accept a drag")
    let startDrag = main.convertPoint(toScreen: keyboard.testCanvas.convert(gap, to: nil))
    drag.begin(at: startDrag, direct: true)
    drag.move(to: CGPoint(x: startDrag.x + 30, y: startDrag.y + 25), direct: true)
    assertThat(frame().origin == CGPoint(x: base.minX + 30, y: base.minY + 25), "Background drag failed")
    drag.finish(cancelled: true, direct: true)
    assertThat(frame() == base && sink.emittedUsages().isEmpty, "Cancelled background drag moved the keyboard or typed")

    for handle in keyboard.testFloatingGrips {
        let edge = handle.edge!
        let rect = handle.convert(handle.bounds, to: nil)
        let point = CGPoint(x: rect.midX, y: rect.midY)
        let hit = main.contentView?.hitTest(point)
        assertThat(hit === handle, "\(edge) grip at \(rect) hit \(String(describing: hit))")
        let screen = main.convertPoint(toScreen: point)
        handle.begin(at: screen, direct: true)
        handle.move(to: CGPoint(x: screen.x + CGFloat(edge.x) * base.width * 0.25,
                                y: screen.y + CGFloat(edge.y) * base.height * 0.15), direct: true)
        assertThat(keyboard.sizePercent == (edge.x == 0 ? 100 : 125)
                   && keyboard.floatingHeightPercent == (edge.y == 0 ? 100 : 115), "Resize coupled the two axes")
        let end = frame()
        if edge.x < 0 { assertThat(end.maxX == base.maxX, "Right edge drifted") }
        if edge.x > 0 { assertThat(end.minX == base.minX, "Left edge drifted") }
        if edge.y < 0 { assertThat(end.maxY == base.maxY, "Top edge drifted") }
        if edge.y > 0 { assertThat(end.minY == base.minY, "Bottom edge drifted") }
        handle.finish(cancelled: true, direct: true)
        assertThat(frame() == base, "Cancelled edge resize changed the frame")
    }

    let fixed = CGPoint(x: base.minX, y: base.maxY)
    let bottomRight = CGPoint(x: base.maxX, y: base.minY)
    corner.begin(at: bottomRight, direct: false)
    corner.move(to: CGPoint(x: bottomRight.x + 100, y: bottomRight.y - base.height / 4), direct: false)
    assertThat(keyboard.sizePercent == 125 && keyboard.floatingHeightPercent == 125
               && frame().minX == fixed.x && frame().maxY == fixed.y,
               "Corner anchor drift")
    corner.move(to: CGPoint(x: bottomRight.x - 80, y: bottomRight.y + base.height / 5), direct: false)
    corner.finish(cancelled: false, direct: false)
    assertThat(keyboard.sizePercent == 80 && frame().width == 320 && frame().maxY == fixed.y, "Diagonal resize")
    keys.trackpadPinch(phase: .began, magnification: 0)
    keys.trackpadPinch(phase: .changed, magnification: 0.25)
    keys.trackpadPinch(phase: .changed, magnification: 0.50)
    assertThat(keyboard.sizePercent == 120 && keyboard.presentationMode == .floating, "Cumulative pinch compounded")
    keys.trackpadPinch(phase: .cancelled, magnification: 0.50)
    assertThat(keyboard.sizePercent == 80, "Pinch cancellation")
    keyboard.resetSize()
    let start = frame()
    func center(_ id: String) -> CGPoint {
        let r = keys.cells.first { $0.spec.id == id }!.frame
        return CGPoint(x: r.midX, y: r.midY)
    }
    let a = center("f"), b = center("j")
    sink.reports.removeAll()
    keys.injectSyntheticTouchDown(id: 4, point: a)
    assertThat(keys.testPinchContacts(.began, [4: a, 5: b]), "Two-finger decision")
    assertThat(keys.testPinchContacts(.moved, [4: a, 5: CGPoint(x: b.x + (b.x - a.x) / 4, y: b.y)]), "Touch spread")
    assertThat(keyboard.sizePercent == 125 && abs(frame().midX - start.midX) <= 1, "Touch pinch geometry")
    assertThat(keys.testPinchContacts(.ended, [4: a]) && keys.testPinchContacts(.ended, [:]), "Remaining touch emitted a key")
    assertThat(!keys.hasActiveDirectContacts && sink.emittedUsages().isEmpty, "Pinch typed a character")

    let beforeCancel = frame()
    assertThat(keys.testPinchContacts(.began, [6: a, 7: b]), "Simultaneous two-finger down")
    assertThat(keys.testPinchContacts(.moved, [6: a, 7: CGPoint(x: a.x + (b.x - a.x) / 2, y: b.y)]),
               "Two-finger contraction")
    assertThat(keyboard.sizePercent == 63, "Shrink did not use initial distance")
    assertThat(keys.testPinchContacts(.cancelled, [:]), "Pinch cancellation was not consumed")
    assertThat(frame() == beforeCancel && keyboard.sizePercent == 125 && sink.emittedUsages().isEmpty,
               "Direct pinch cancellation changed position or text")

    // The same two fingers with only normal typing jitter still deliver both keys.
    keys.injectSyntheticTouchDown(id: 4, point: a)
    assertThat(keys.testPinchContacts(.began, [4: a, 5: b]), "New touch pair")
    assertThat(keys.testPinchContacts(.moved, [4: a, 5: CGPoint(x: b.x + 1, y: b.y)]), "Small jitter")
    assertThat(!keys.testPinchContacts(.ended, [5: b]), "Ordinary release swallowed")
    keys.injectSyntheticTouchUp(id: 4)
    keys.injectSyntheticTouchUp(id: 5)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.06))
    assertThat(sink.emittedUsages() == [9, 13] && keyboard.sizePercent == 125, "Floating rollover disrupted")

    keyboard.setPreviewSource(chinese: true)
    assertThat(keys.currentSourceName == "拼音", "Space label")
    let snap = OPDCandidateSnapshot(isComposing: true, preedit: "ni hao", candidates: ["你好", "拟好"], generation: 42)
    keyboard.showPreviewCandidates(snap)
    keys.injectSyntheticTouchDown(id: 8, point: a)
    keyboard.setSizePercent(100)
    assertThat(keys.testPinchContacts(.ended, [:]) && !keys.hasActiveDirectContacts, "Resize did not cancel a held key")
    assertThat(sink.emittedUsages() == [9, 13], "Resizing emitted an interrupted press")
    let sliderStart = frame()
    keys.syncAllLayersNow()
    let rebuilds = keys.keyplaneRebuildCount
    for step in Array(60...150) + [100] {
        keyboard.setSizePercent(step, from: sliderStart)
        assertThat(abs(frame().midX - sliderStart.midX) <= 0.5 && abs(frame().midY - sliderStart.midY) <= 0.5,
                   "Continuous adjustment moved the keyboard")
        keys.syncAllLayersNow()
    }
    assertThat(keys.keyplaneRebuildCount == rebuilds, "A floating scale change rebuilt key bitmaps")
    for percent in [60, 150, 90, 250, 100] {
        keyboard.setSizePercent(percent)
        let size = frame().size
        assertThat(size.width == CGFloat(4 * percent) && abs(size.width * 258 / 352 - size.height) < 1.01,
                   "Floating aspect ratio")
        let rect = corner.convert(corner.bounds, to: nil)
        assertThat(main.contentView?.hitTest(CGPoint(x: rect.midX, y: rect.midY)) === corner,
                   "Corner not hittable at \(percent)%")
        let buttonPoint = keys.convert(center("f"), to: nil)
        assertThat(main.contentView?.hitTest(buttonPoint) === keys, "Transformed key hit failed")
        let visible = keys.convert(buttonPoint, from: nil)
        assertThat(hypot(visible.x - a.x, visible.y - a.y) < 0.01, "Touch mapping drift")
        let candidate = bar.debugCandidateSnapshots()[0].frame
        let wordPoint = bar.convert(CGPoint(x: candidate.midX, y: candidate.midY), to: nil)
        assertThat(main.contentView?.hitTest(wordPoint) === bar && bar.candidateState == snap, "Lost live candidate")
        keyboard.topBarDidToggleCandidateGrid()
        keyboard.setSizePercent(percent == 150 ? 60 : 150)
        assertThat(!keyboard.testGrid.isHidden && keys.isHidden, "Resize dismissed candidate grid")
        assertThat(keyboard.testGrid.candidateState == snap && !keyboard.testGrid.frame.intersects(corner.frame), "Grid collides with grip")
        keyboard.topBarDidToggleCandidateGrid()
    }
    // Physical Pad at 225% with its right-hand Dock. The old maximum was 533 pt.
    let pad = CGRect(x: 0, y: 0, width: 1508, height: 1067)
    let visible = CGRect(x: 0, y: 0, width: 1454, height: 1036)
    let limits = ErhaiDisplay.limits(mode: .floating, screen: pad, visible: visible)
    let largest = ErhaiDisplay.frame(mode: .floating, screen: pad, visible: visible,
                                    percent: limits.width, heightPercent: limits.height)
    assertThat(largest == visible.insetBy(dx: 6, dy: 6) && limits.width == 406 && limits.height == 393,
               "Floating zoom should reach the whole usable Pad area")
    keyboard.setFloatingSize(width: 1000, height: 150)
    assertThat(frame().width == 1684 && frame().height == 439 && keyboard.sizePercent == 421,
               "Width cannot fill the screen independently")
    for (width, height) in [(421, 150), (200, 405), (60, 380), (400, 60), (250, 250)] {
        keyboard.setFloatingSize(width: width, height: height)
        let unit = keys.convert(CGSize(width: 1, height: 1), to: nil)
        assertThat(abs(abs(unit.width) - abs(unit.height)) < 0.03, "Stretched label at \(width) x \(height)")
        for cell in keys.cells where cell.spec.role != .spacer {
            let hit = keys.convert(center(cell.spec.id), to: nil)
            assertThat(main.contentView?.hitTest(hit) === keys, "Missing \(cell.spec.id) at \(width) x \(height)")
        }
        assertThat(bar.candidateState == snap && desk.contains(frame()), "Candidate or screen lost at large size")
    }
    keyboard.setFloatingSize(width: 200, height: 100)
    keys.trackpadPinch(phase: .began, magnification: 0)
    keys.trackpadPinch(phase: .changed, magnification: 3)
    assertThat(keyboard.sizePercent == 421 && keyboard.floatingHeightPercent == 211,
               "Pinch changed aspect after one axis reached the screen")
    keys.trackpadPinch(phase: .ended, magnification: 3)
    keyboard.setFloatingSize(width: 111, height: 93)
    keyboard.testDisplay = upright
    assertThat(keyboard.sizePortrait && keyboard.sizePercent == 100 && upright.contains(frame()), "Portrait reset")
    for (index, mode) in OPDKeyboardPresentationMode.allCases.enumerated() {
        keyboard.presentationMode = mode
        assertThat(keyboard.sizePercent == 100, "Portrait inherited landscape size")
        keyboard.setSizePercent(89 + index)
    }
    keyboard.hide(animated: false)
    let restored = OPDKeyboardController(bridge: sink.bridge, preferences: prefs)
    for (display, values) in [(desk, [81, 111, 133]), (upright, [89, 90, 91])] {
        restored.testDisplay = display
        for (index, mode) in OPDKeyboardPresentationMode.allCases.enumerated() {
            restored.presentationMode = mode
            assertThat(restored.sizePercent == values[index], "Size lost on relaunch \(mode), \(display)")
            if mode == .floating {
                assertThat(restored.floatingHeightPercent == (display == desk ? 93 : 90), "Height lost on relaunch")
            }
        }
    }
    restored.resetSize()
    assertThat(restored.sizePercent == 100, "Default reset")
    restored.testDisplay = desk
    assertThat(restored.sizePercent == 133, "Reset affected another size group")
    restored.testDisplay = upright
    assertThat(restored.sizePercent == 100, "Reset was not persisted")
    restored.presentationMode = .floating
    assertThat(restored.sizePercent == 90, "Reset changed another mode on the same display")
    let older = TestDefaults()
    older.set(119, forKey: KeyboardSize(mode: .floating, portrait: false).preferenceKey)
    let migrated = OPDKeyboardController(bridge: sink.bridge, preferences: older)
    migrated.testDisplay = desk
    migrated.presentationMode = .floating
    assertThat(migrated.sizePercent == 119 && migrated.floatingHeightPercent == 119, "Older uniform sizes changed shape")
    assertThat(NSApp.windows.allSatisfy { !$0.isVisible }, "Unexpected window during resize tests")
    print("PASS resize: eight transparent edge and corner targets, screen limits, independent axes, aspect-safe glyphs, drag, pinch, hit testing, saved sizes and migration")
}

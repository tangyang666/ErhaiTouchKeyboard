// SPDX-License-Identifier: BSD-2-Clause-Patent
import AppKit

#if !ERHAI_HEADLESS || !ERHAI_SIMULATED
#error("The panel controller tests must be offscreen and use the recording transport.")
#endif

final class TestDefaults: UserDefaults {
    private var values: [String: Any] = [:]
    override func object(forKey defaultName: String) -> Any? { values[defaultName] }
    override func integer(forKey defaultName: String) -> Int { values[defaultName] as? Int ?? 0 }
    override func set(_ value: Any?, forKey defaultName: String) {}
    override func set(_ value: Int, forKey defaultName: String) { values[defaultName] = value }
    override func set(_ value: Bool, forKey defaultName: String) { values[defaultName] = value }
    override func bool(forKey defaultName: String) -> Bool { values[defaultName] as? Bool ?? false }
}

@MainActor
func testPanels() {
    let sink = ReportRecorder()
    let bridge = sink.bridge
    assertThat(bridge.start(), "Recording transport")
    let keyboard = OPDKeyboardController(bridge: bridge, preferences: TestDefaults())
    bridge.mayType = { true }
    keyboard.quickTypeEnabled = false
    keyboard.showEdgeCapsule = false
    var transitions: [Bool] = []
    keyboard.onVisibilityChanged = { transitions.append($0) }
    keyboard.start()
    keyboard.canPresent = { false }
    keyboard.show(animated: false)
    assertThat(!keyboard.isVisible, "Unavailable session still opened a panel")
    keyboard.canPresent = { true }
    keyboard.show(animated: false)
    keyboard.setPreviewSource(chinese: true)
    let main = keyboard.testPanel, keys = keyboard.testKeys, bar = keyboard.testBar, grid = keyboard.testGrid
    assertThat(keyboard.isVisible && !main.canBecomeKey && !main.canBecomeMain, "Focus-taking window")
    assertThat(bar.window === main && !main.ignoresMouseEvents, "Docked bar detached")
    keyboard.presentationMode = .split
    assertThat(bar.window != nil && bar.window !== main && main.ignoresMouseEvents, "Split touch routing")
    assertThat(keyboard.testSplitBackdrop && keys.isSplitLayout && !keys.isHidden, "Split keyplane")
    func snapshot(_ generation: UInt64) -> OPDCandidateSnapshot {
        OPDCandidateSnapshot(isComposing: true, preedit: "ni", caretIndex: 2,
                             candidates: generation == 1 ? ["你", "泥"] : ["拟", "呢"], generation: generation)
    }
    var selected: [UInt64] = []
    keyboard.previewCandidate = { msg in
        if case .selectCandidate(let index, let generation) = msg {
            assertThat(index == 0, "Wrong candidate index")
            selected.append(generation)
        }
    }
    keyboard.showPreviewCandidates(snapshot(1))
    guard let first = bar.debugCandidateSnapshots().first else { fatalError("Empty candidate geometry") }
    let point = NSPoint(x: first.frame.midX, y: first.frame.midY)
    bar.beginTestPress(point)
    keyboard.showPreviewCandidates(snapshot(2))
    bar.endTestPress(point)
    assertThat(selected.isEmpty, "Released onto a different strip candidate")
    bar.beginTestPress(point)
    bar.endTestPress(point)
    assertThat(selected == [2], "Current strip candidate not selectable")
    keyboard.topBarDidToggleCandidateGrid()
    assertThat(!grid.isHidden && keys.isHidden && !main.ignoresMouseEvents && bar.window === main
               && !keyboard.testSplitBackdrop, "Grid not using the full-width panel")
    let gridPoint = CGPoint(x: 20, y: 20)
    grid.beginTestPress(gridPoint)
    keyboard.showPreviewCandidates(snapshot(3))
    grid.endTestPress(gridPoint)
    assertThat(selected == [2] && !grid.isHidden, "Released onto a replaced grid candidate")
    grid.beginTestPress(gridPoint)
    grid.endTestPress(gridPoint)
    assertThat(selected == [2, 3] && grid.isHidden && !keys.isHidden && main.ignoresMouseEvents
               && keyboard.testSplitBackdrop && bar.window !== main, "Failed to restore split touch routing")
    keyboard.topBarDidToggleCandidateGrid()
    keyboard.showPreviewCandidates(.empty)
    assertThat(grid.isHidden && bar.window !== main && !keyboard.isComposing, "Empty grid persisted")
    keyboard.showPreviewCandidates(snapshot(4))
    keyboard.topBarDidToggleCandidateGrid()
    keyboard.clearField(.password)
    keyboard.showPreviewCandidates(snapshot(5))
    keyboard.topBarDidSelectCandidate(index: 0, generation: 5)
    assertThat(keyboard.secureContext && !keyboard.isComposing && grid.isHidden
               && selected == [2, 3], "Secure focus accepted an IME update")
    keyboard.clearField(.normal)
    keyboard.presentationMode = .floating
    assertThat(bar.window === main && !main.ignoresMouseEvents && keys.isCompactFloating, "Floating mode")
    keyboard.presentationMode = .docked
    keys.syncAllLayersNow()
    guard let cmd = keys.cells.first(where: { $0.spec.id == "cmd_l" }) else { fatalError("Missing Cmd") }
    keys.injectSyntheticTouchDown(id: 10, point: CGPoint(x: cmd.frame.midX, y: cmd.frame.midY))
    assertThat(sink.sentReports.last?.mods == 8, "Cmd down")
    keyboard.presentationMode = .split
    assertThat(sink.sentReports.last?.mods == 0, "Mode change retained a held key")
    keys.sendComboTap(mods: 0, usage: 4)
    keyboard.hide(animated: false)
    assertThat(!keyboard.isVisible && main.ignoresMouseEvents && bar.window === main
               && sink.sentReports.last?.keys.isEmpty == true, "Hidden panel retained input")
    keyboard.showPreviewCandidates(snapshot(6))
    assertThat(!keyboard.isComposing, "Hidden panel accepted candidates")
    keyboard.show(animated: false)
    keyboard.notifyExternalKeyboardChanged(true)
    assertThat(!keyboard.isVisible, "Hardware keyboard did not suppress panel")
    keyboard.stop()
    keyboard.show(animated: false)
    assertThat(!keyboard.isVisible && !keyboard.running && transitions == [true, false, true, false], "Stop or transitions")
    assertThat(NSApp.windows.allSatisfy { !$0.isVisible }, "Unexpected onscreen window")
    bridge.stop()
    print("PASS panels: mode switching, split hit windows, candidate replacement, secure focus, dismissal and stop")
}

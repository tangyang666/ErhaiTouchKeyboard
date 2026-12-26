// SPDX-License-Identifier: BSD-2-Clause-Patent
import AppKit
import Foundation

@MainActor
func testLayouts() throws {
    let view = OPDMultiTouchKeyView(frame: .zero)
    view.dictationEnabled = true
    var count = 0
    var smallestLetter: CGFloat = .greatestFiniteMagnitude
    let kinds: [OPDInputContextKind] = [.normal, .url, .email, .terminal, .search, .messaging, .password]
    for percent in [150, 175, 200, 225, 250] {
        let w = (3392 * 100 + percent / 2) / percent
        let h = (2400 * 100 + percent / 2) / percent
        for angle in [0, 90, 180, 270] {
            let portrait = angle == 90 || angle == 270
            let screen = CGRect(x: -2100, y: 31, width: portrait ? h : w, height: portrait ? w : h)
            let visible = CGRect(x: screen.minX + 19, y: screen.minY + 58,
                                 width: screen.width - 19, height: screen.height - 58 - 31)
            let point = ErhaiDisplay.appKitPoint(x: 0, y: 0, frame: screen, rotation: angle)
            let expected = [0: CGPoint(x: screen.minX, y: screen.maxY),
                            90: CGPoint(x: screen.maxX, y: screen.maxY),
                            180: CGPoint(x: screen.maxX, y: screen.minY),
                            270: CGPoint(x: screen.minX, y: screen.minY)]
            assertThat(point == expected[angle], "Wrong origin at \(angle)°")
            for keyboardPercent in [60, 100, 150, 250, 600] {
                for mode in OPDKeyboardPresentationMode.allCases {
                    let panel = ErhaiDisplay.frame(mode: mode, screen: screen, visible: visible, percent: keyboardPercent)
                    assertThat(visible.contains(panel), "Keyboard is offscreen at \(percent)% / \(angle)°")
                    if mode == .floating {
                        for origin in [CGPoint(x: -9000, y: -8000), CGPoint(x: 9000, y: 8000)] {
                            let clamped = ErhaiDisplay.frame(mode: mode, screen: screen, visible: visible, floatingOrigin: origin, percent: keyboardPercent)
                            assertThat(visible.contains(clamped), "Drag left screen")
                        }
                    } else {
                        assertThat(panel.width > visible.width * 0.97 && panel.minY >= visible.minY + 6,
                                   "Mini width cap or Dock overlap")
                        if percent == 200 && keyboardPercent == 100 && !portrait {
                            assertThat(panel.height == (mode == .split ? 408 : 402), "Default scale height")
                        }
                    }
                    let logical = mode == .floating
                        ? ErhaiDisplay.frame(mode: mode, screen: screen, visible: visible).size : panel.size
                    let geometry = ErhaiDisplay.content(in: logical, floating: mode == .floating)
                    assertThat(!geometry.grip.intersects(geometry.bar), "Grip over toolbar")
                    assertThat(!geometry.bar.intersects(geometry.keys), "Toolbar overlap")
                    view.isCompactFloating = mode == .floating
                    view.isPortrait = portrait
                    view.isSplitLayout = mode == .split
                    view.frame = geometry.keys
                    let wings = ErhaiDisplay.wings(in: view.bounds)
                    for style in OPDLandscapeLayoutStyle.allCases {
                        view.landscapeStyle = style
                        for language in [true, false] {
                            view.isChineseActive = language
                            for context in kinds {
                                view.inputContextKind = context
                                for layer in [OPDKeyboardLayer.letters, .numbers, .symbols] {
                                    view.currentLayer = layer
                                    let cells = view.cells.filter { $0.spec.role != .spacer }
                                    assertThat(!cells.isEmpty, "Missing layout")
                                    assertThat(cells.contains { $0.spec.role == .dictation } == (context != .password),
                                               "Missing dictation key or visible in password mode")
                                    if let mic = cells.firstIndex(where: { $0.spec.role == .dictation }) {
                                        assertThat(cells.indices.contains(mic + 1) && cells[mic + 1].spec.role == .dismiss,
                                                   "Microphone key must be beside the minimize key")
                                    }
                                    assertThat(Set(cells.map { $0.spec.id }).count == cells.count, "Duplicate key ID for \(mode) / \(layer)")
                                    assertThat(Set(cells.map { $0.frame.minY }).count == 4, "Missing key row")
                                    var previous: CGRect?
                                    for cell in cells {
                                        assertThat(view.bounds.contains(cell.frame), "Clipped key \(cell.spec.id), mode \(mode)")
                                        assertThat(cell.frame.width >= 14 && cell.frame.height >= 28, "Unusable key \(cell.spec.id)")
                                        if let p = previous { assertThat(!p.intersects(cell.frame), "Overlapping \(cell.spec.id)") }
                                        previous = cell.frame
                                        if mode == .split {
                                            assertThat(wings.contains { $0.contains(cell.frame) },
                                                       "Key \(cell.spec.id) in click-through gap")
                                        }
                                    }
                                    if layer == .letters {
                                        let letters = cells.filter { $0.spec.id.count == 1 && $0.spec.id.first?.isLetter == true }
                                        assertThat(letters.count >= 26, "Letters missing")
                                        smallestLetter = min(smallestLetter, letters.map(\.frame.width).min()!)
                                    }
                                    if mode == .split {
                                        let split = Set(cells.map { $0.spec.id })
                                        assertThat(split.contains("space_l") && split.contains("space_r"), "Dual spacebars")
                                        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
                                        assertThat(!wings.contains { $0.contains(center) }, "Gap is interactive")
                                    }
                                    count += 1
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    assertThat(count == 25200, "Scale/rotation coverage")
    print("PASS layout: \(count) layouts, five keyboard sizes, five display scales, four rotations, three forms, two styles, two languages, seven contexts, three layers. Narrowest letter \(Int(smallestLetter)) pt")
    let actual = OPDCandidateSnapshot(isComposing: true, preedit: "ni", caretIndex: 2,
       candidates: ["你","拟","泥","妮","逆","腻","呢","尼","匿","霓","倪","昵"], generation: 3)
    let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".build/OPD2409")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    try drawKeyboard(in: output, name: "landscape", mode: .docked, dark: false)
    try drawKeyboard(in: output, name: "landscape-pro", mode: .docked, dark: true, pro: true)
    try drawKeyboard(in: output, name: "portrait-pinyin", mode: .docked, dark: true, portrait: true, pinyin: actual)
    try drawKeyboard(in: output, name: "split", mode: .split, dark: false)
    try drawKeyboard(in: output, name: "split-pinyin", mode: .split, dark: true, pinyin: actual)
    try drawKeyboard(in: output, name: "floating", mode: .floating, dark: true, pinyin: actual)
    try drawKeyboard(in: output, name: "candidates", mode: .floating, dark: false, pinyin: actual, expanded: true)
    try drawKeyboard(in: output, name: "floating-small", mode: .floating, dark: true, pinyin: actual, zoom: 60)
    try drawKeyboard(in: output, name: "floating-large", mode: .floating, dark: true, pinyin: actual, zoom: 250)
    try drawKeyboard(in: output, name: "docked-small", mode: .docked, dark: false, zoom: 60)
    try drawKeyboard(in: output, name: "split-small", mode: .split, dark: true, pinyin: actual, zoom: 60)
    print("PASS renders: eleven AppKit PNGs at OPD2409 200% scale")
}

@MainActor
private func drawKeyboard(in output: URL, name: String, mode: OPDKeyboardPresentationMode,
                          dark: Bool, pro: Bool = false, portrait: Bool = false,
                          pinyin: OPDCandidateSnapshot? = nil, expanded: Bool = false, zoom: Int = 100) throws {
    let screen = CGRect(x: 0, y: 0, width: portrait ? 1200 : 1696, height: portrait ? 1696 : 1200)
    let sink = ReportRecorder()
    assertThat(sink.bridge.start(), "Screenshot transport")
    let keyboard = OPDKeyboardController(bridge: sink.bridge, preferences: TestDefaults())
    keyboard.testDisplay = screen
    keyboard.themeMode = dark ? .dark : .light
    keyboard.presentationMode = mode
    keyboard.landscapeLayoutStyle = pro ? .pro : .comfort
    keyboard.quickTypeEnabled = false
    keyboard.start()
    keyboard.show(animated: false)
    defer { keyboard.stop(); sink.bridge.stop() }
    keyboard.setPreviewSource(chinese: pinyin != nil)
    keyboard.setSizePercent(zoom)
    keyboard.testBar.contextKind = pro ? .terminal : .normal
    keyboard.testKeys.inputContextKind = pro ? .terminal : .normal
    if let pinyin { keyboard.showPreviewCandidates(pinyin) }
    if expanded { keyboard.topBarDidToggleCandidateGrid() }
    let container = keyboard.testRenderView
    let frame = keyboard.currentPanelFrame
    let content = ErhaiDisplay.content(in: keyboard.testCanvas.bounds.size, floating: mode == .floating)
    keyboard.testBar.syncLayerNow()
    keyboard.testKeys.syncAllLayersNow()
    container.layoutSubtreeIfNeeded()
    guard let rep = container.bitmapImageRepForCachingDisplay(in: container.bounds) else { fatalError("Bitmap") }
    container.cacheDisplay(in: container.bounds, to: rep)
    if mode == .floating {
        let inset = Int(CGFloat(rep.pixelsWide) * 5 / keyboard.testCanvas.bounds.width)
        for x in [inset, rep.pixelsWide - inset - 1] {
            for y in [inset, rep.pixelsHigh - inset - 1] {
                let alpha = rep.colorAt(x: x, y: y)?.alphaComponent ?? 1
                assertThat(alpha < 0.01, "Visible resize bracket or shadow at \(zoom)%")
            }
        }
    }
    if mode == .split {
        let center = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.alphaComponent ?? 1
        assertThat(center < 0.01, "Opaque split center")
        let barY = Int(CGFloat(rep.pixelsHigh) * (1 - content.bar.midY / frame.height))
        let backing = rep.colorAt(x: rep.pixelsWide / 2, y: barY)?.alphaComponent ?? 0
        assertThat(backing > 0.6, "Unbacked split toolbar")
    }
    guard let bytes = rep.representation(using: .png, properties: [:]) else { fatalError("PNG") }
    assertThat(bytes.count > 20_000, "Blank render \(name)")
    try bytes.write(to: output.appendingPathComponent(name + ".png"))
}

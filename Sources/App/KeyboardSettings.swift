// SPDX-License-Identifier: BSD-2-Clause-Patent
// Keyboard-only settings adapted from Mini OPDSettingsViews.swift:126-224.
import AppKit
import SwiftUI

struct KeyboardSettings: View {
    @ObservedObject var keyboard: OPDKeyboardController
    @State private var sliderStart: CGRect?

    private func previewSize(_ percent: Int, height: Bool) {
        if !keyboard.isVisible { keyboard.show(animated: false) }
        if keyboard.presentationMode == .floating {
            keyboard.setFloatingSize(width: height ? keyboard.sizePercent : percent,
                                     height: height ? percent : keyboard.floatingHeightPercent, from: sliderStart)
        } else {
            keyboard.setSizePercent(percent, from: sliderStart)
        }
    }

    private func sizeSlider(_ title: String, percent: Int, height: Bool) -> some View {
        HStack(spacing: 10) {
            Text(title)
            Slider(value: Binding(get: {
                       Double(height && keyboard.presentationMode == .floating ? keyboard.floatingHeightPercent : keyboard.sizePercent)
                   },
                                  set: { previewSize(Int($0.rounded()), height: height) }),
                   in: Double(KeyboardSize.minimum)...Double(height ? keyboard.sizeLimits.height : keyboard.sizeLimits.width),
                   onEditingChanged: { editing in
                       if editing && !keyboard.isVisible { keyboard.show(animated: false) }
                       sliderStart = editing ? keyboard.currentPanelFrame : nil
                   })
                .labelsHidden()
                .accessibilityLabel(title)
                .accessibilityValue("\(percent)%")
            Text("\(percent)%").monospacedDigit().frame(minWidth: 38, alignment: .trailing)
        }
        .font(.caption).foregroundStyle(.secondary)
    }

    var body: some View {
        Form {
            Section("外观与形态") {
                Picker("键盘外观", selection: $keyboard.themeMode) {
                    ForEach(OPDKeyboardThemeMode.allCases, id: \.rawValue) { theme in
                        Label(theme.label, systemImage: theme.symbol).tag(theme)
                    }
                }.pickerStyle(.segmented)
                Picker("键盘形态", selection: $keyboard.presentationMode) {
                    ForEach(OPDKeyboardPresentationMode.allCases, id: \.rawValue) { mode in
                        Label(mode.label, systemImage: mode.symbol).tag(mode)
                    }
                }.pickerStyle(.segmented)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("键盘大小")
                        Text(keyboard.sizePortrait ? "竖屏" : "横屏")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("恢复默认") {
                            if !keyboard.isVisible { keyboard.show(animated: false) }
                            keyboard.resetSize()
                        }
                        .disabled(keyboard.sizePercent == 100
                                  && (keyboard.presentationMode != .floating || keyboard.floatingHeightPercent == 100))
                    }
                    if keyboard.presentationMode == .floating {
                        sizeSlider("宽度", percent: keyboard.sizePercent, height: false)
                        sizeSlider("高度", percent: keyboard.floatingHeightPercent, height: true)
                        Text("拖空白处移动。拖边调整宽或高，拖角同时调整宽高。双指捏合整体缩放。")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        sizeSlider("高度", percent: keyboard.sizePercent, height: true)
                        Text("拖动键盘上边缘调整高度。每种形态分别记住横竖屏尺寸。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
                Picker("横屏布局", selection: $keyboard.landscapeLayoutStyle) {
                    ForEach(OPDLandscapeLayoutStyle.allCases, id: \.rawValue) { style in
                        Text(style.label).tag(style)
                    }
                }.pickerStyle(.segmented)
            }
            Section("输入") {
                Toggle("英文预测", isOn: $keyboard.quickTypeEnabled)
                Toggle("滑行输入（实验性）", isOn: $keyboard.quickPathEnabled)
                Toggle("动态调整相邻按键热区（实验性）", isOn: $keyboard.dynamicHitBiasEnabled)
                #if !ERHAI_SIMULATED
                Toggle("按键音", isOn: $keyboard.keySoundEnabled)
                #endif
            }
            #if !ERHAI_SIMULATED
            Section("语音输入") {
                Toggle("显示麦克风键", isOn: $keyboard.dictationEnabled)
                Button("打开系统键盘设置") { SystemDictation.openSettings() }
                Text("开启系统听写并选择语言。点选输入框，轻点键盘右下角的麦克风即可听写。")
                    .font(.caption).foregroundStyle(.secondary)
                Text("应用没有听写菜单时，在系统听写快捷键中点「自定义」，长按麦克风再松开即可录入 ⌃⇧F12。以后在该应用长按麦克风即可听写。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("唤起与收起") {
                if !keyboard.inputEnabled {
                    Button("允许虚拟键盘向其他应用输入…") { keyboard.requestInputAccess?() }
                }
                Toggle("自动收起后保留悬浮按钮", isOn: $keyboard.showEdgeCapsule)
                Toggle("进入输入框时自动展开", isOn: $keyboard.autoPopupEnabled)
                Text("点右下角缩小为悬浮按钮，点按钮展开。长按右下角可切换键盘形态。")
                    .font(.caption).foregroundStyle(.secondary)
                if !AXIsProcessTrusted() {
                    Label("轻点麦克风需要辅助功能授权。普通打字和长按听写快捷键无需此授权。", systemImage: "info.circle")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            #endif
            Section("组合键面板置顶项") {
                ForEach(keyboard.customShortcuts.indices, id: \.self) { index in
                    Picker("快捷键 \(index + 1)", selection: Binding(
                        get: { keyboard.customShortcuts[index].id },
                        set: { id in
                            if let shortcut = OPDCustomShortcut.presets.first(where: { $0.id == id }) {
                                keyboard.customShortcuts[index] = shortcut
                            }
                        }
                    )) {
                        ForEach(OPDCustomShortcut.presets) { shortcut in
                            Label(shortcut.label, systemImage: shortcut.symbol ?? "command").tag(shortcut.id)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 420, minHeight: 420)
    }
}

@MainActor
final class SettingsWindow {
    private var window: NSWindow?
    func dismiss() { window?.orderOut(nil) }
    func show(for keyboard: OPDKeyboardController) {
        if window == nil {
            let win = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 470, height: 624),
                               styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            win.title = "键盘设置"
            win.isReleasedWhenClosed = false
            win.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 3)
            win.contentView = NSHostingView(rootView: KeyboardSettings(keyboard: keyboard))
            win.center()
            if let visible = ErhaiDisplay.screen?.visibleFrame {
                // Leave the center grip and the default floating position visible.
                let left = visible.width >= 2 * win.frame.width + 120 ? visible.minX + 24 : visible.midX - win.frame.width / 2
                win.setFrameTopLeftPoint(CGPoint(x: left, y: visible.maxY - 24))
            }
            window = win
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

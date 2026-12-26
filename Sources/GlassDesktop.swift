// SPDX-License-Identifier: BSD-2-Clause-Patent
import AppKit

// One IMK server, one HID for this user. Removing the HID signals a permanent
// failure to erhai-osk, so temporary withdrawals stop only the panel and input.
@MainActor
final class GlassDesktop {
    let bridge: OPDTouchBridge
    let keyboard: OPDKeyboardController
    var session = DesktopSession()
    private(set) var dictation = SystemDictation()
    private var changing = false
    private var field: CGRect?

    init(bridge: OPDTouchBridge, preferences: UserDefaults) {
        self.bridge = bridge
        keyboard = OPDKeyboardController(bridge: bridge, preferences: preferences)
        bridge.mayType = { [weak self] in
            guard let self else { return false }
            return !self.changing && self.keyboard.isVisible && self.allowed
        }
        keyboard.canPresent = { [weak self] in self?.allowed == true }
        keyboard.onFocusSettingsChanged = { [weak self] in self?.presentField() }
        GlassObserve { [weak self] event, caret in self?.focus(event, caret) }
    }

    var allowed: Bool {
        guard session.allowed, bridge.hidConnected, !bridge.hasExternalHardwareKeyboard else { return false }
        #if ERHAI_SIMULATED
        return true
        #else
        let login = DesktopSession.currentLogin()
        return login.loggedIn && login.onConsole && !login.locked && SystemKeyboard.enabled == false
        #endif
    }

    func reconcile() {
        #if !ERHAI_SIMULATED
        let login = DesktopSession.currentLogin()
        session.loggedIn = login.loggedIn
        session.onConsole = login.onConsole
        session.locked = login.locked
        session.systemKeyboard = SystemKeyboard.enabled != false
        let others = ["org.erhai.keyboard", "org.erhai.keyboard.managed", "org.erhai.vkeyboard"]
        session.otherKeyboard = NSWorkspace.shared.runningApplications.contains {
            !$0.isTerminated && others.contains($0.bundleIdentifier ?? "")
        }
        #endif
        if allowed {
            if !keyboard.running { keyboard.start() }
        } else {
            GlassForget()
            field = nil
            changing = false
            dictation = SystemDictation()
            if keyboard.running { keyboard.stop() }
        }
    }

    private func presentField() {
        if let field, keyboard.autoPopupEnabled { keyboard.show(field: field) }
    }

    func focus(_ event: GlassFocus, _ caret: CGRect) {
        reconcile()
        guard keyboard.running else { return }
        // The panel is still visible during a handoff. Also discard touches
        // made in that interval before we permit the next field to type.
        if changing || event == .changing { keyboard.clearField() }
        changing = event == .changing
        field = nil
        if changing {
            dictation = SystemDictation()
        } else if event == .field {
            field = caret
            presentField()
        } else {
            keyboard.hide()
        }
    }
}

#if !ERHAI_SIMULATED
@main @MainActor
final class GlassApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static func main() {
        // A diagnostic invocation must not publish another input device.
        if CommandLine.arguments.dropFirst().contains("--layout") {
            fputs("Layout diagnostics require the stock keyboard.\n", stderr)
            exit(64)
        }
        guard geteuid() != 0, DesktopSession.currentLogin().loggedIn else { exit(1) }
        let app = NSApplication.shared
        let delegate = GlassApp()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    private let desktop = GlassDesktop(bridge: OPDTouchBridge(),
        preferences: UserDefaults(suiteName: "org.erhai.keyboard") ?? .standard)
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let settings = SettingsWindow()
    private lazy var controls = KeyboardStatusMenu(keyboard: desktop.keyboard)
    private var apps: NSKeyValueObservation?

    func applicationDidFinishLaunching(_ note: Notification) {
        let keyboard = desktop.keyboard
        let bridge = desktop.bridge
        controls.openSettings = { [weak self] in
            guard let self, self.desktop.allowed else { return }
            self.settings.show(for: self.desktop.keyboard)
        }
        controls.quit = { if GlassCanTerminate() { NSApp.terminate(nil) } }
        keyboard.requestSystemDictation = { [weak self] anchor in
            guard let self else { return }
            self.desktop.dictation.request(from: self.desktop.keyboard, anchor: anchor)
        }
        keyboard.onVisibilityChanged = { [weak self] _ in self?.updateIcon() }
        item.menu = NSMenu()
        item.menu?.delegate = self
        bridge.onDeviceFailure = { exit(1) }
        guard GlassServe({ [weak self] in self?.desktop.allowed == true }), bridge.start() else { exit(1) }
        bridge.onExternalKeyboardChanged = { [weak self] _ in self?.refresh() }
        let workspace = NSWorkspace.shared
        apps = workspace.observe(\.runningApplications) { [weak self] _, _ in
            DispatchQueue.main.async { self?.refresh() }
        }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.notificationCenter.addObserver(self, selector: #selector(changed), name: name, object: nil)
        }
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked",
                     "UniversalAccessDomainAssistiveControlSettingsDidChangeNotification"] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(changed),
                name: .init(name), object: nil, suspensionBehavior: .deliverImmediately)
        }
        refresh()
    }

    @objc private func changed(_ note: Notification) {
        switch note.name {
        case NSWorkspace.willSleepNotification: desktop.session.sleeping = true
        case NSWorkspace.didWakeNotification: desktop.session.sleeping = false
        case NSWorkspace.screensDidSleepNotification: desktop.session.displaySleeping = true
        case NSWorkspace.screensDidWakeNotification: desktop.session.displaySleeping = false
        case NSWorkspace.sessionDidResignActiveNotification: desktop.session.sessionInactive = true
        case NSWorkspace.sessionDidBecomeActiveNotification: desktop.session.sessionInactive = false
        case .init("com.apple.screenIsLocked"): desktop.session.lockNotified = true
        case .init("com.apple.screenIsUnlocked"): desktop.session.lockNotified = false
        default: CFPreferencesAppSynchronize("com.apple.universalaccess" as CFString)
        }
        refresh()
    }

    private func refresh() {
        desktop.reconcile()
        if !desktop.keyboard.running { settings.dismiss() }
        updateIcon()
    }

    private func updateIcon() {
        let icon = desktop.keyboard.isVisible ? "keyboard.fill" : "keyboard"
        item.button?.image = NSImage(systemSymbolName: icon, accessibilityDescription: "虚拟键盘")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refresh()
        let status = desktop.session.status ?? (desktop.bridge.hasExternalHardwareKeyboard ? "实体键盘已连接" : nil)
        controls.populate(menu, status: status, canRetry: false)
    }

    func applicationWillTerminate(_ note: Notification) {
        desktop.keyboard.stop()
        desktop.bridge.stop()
    }
}
#endif

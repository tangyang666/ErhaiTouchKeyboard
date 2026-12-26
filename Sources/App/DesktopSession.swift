// SPDX-License-Identifier: BSD-2-Clause-Patent
import AppKit

/// Login and locked desktops always belong to the system keyboard. Wake
/// cannot undo a simultaneous lock, display sleep or inactive user switch.
struct DesktopSession: Equatable {
    var loggedIn = false
    var onConsole = false
    var locked = true
    var lockNotified = false
    var sleeping = false
    var displaySleeping = false
    var sessionInactive = false
    var systemKeyboard = false
    var otherKeyboard = false
    var deviceFailed = false

    var status: String? {
        if !loggedIn || !onConsole || locked || lockNotified || sessionInactive { return "已暂停，等待解锁当前桌面" }
        if sleeping || displaySleeping { return "已暂停，等待唤醒" }
        if systemKeyboard { return "系统辅助键盘已启用，虚拟键盘已让出输入" }
        if otherKeyboard { return "已检测到另一个虚拟键盘实例" }
        if deviceFailed { return "虚拟 HID 设备不可用，请检查目标系统签名和授权" }
        return nil
    }

    var allowed: Bool { status == nil }

    static func currentLogin() -> (loggedIn: Bool, onConsole: Bool, locked: Bool) {
        guard geteuid() != 0, let session = CGSessionCopyCurrentDictionary() as? [String: Any] else {
            return (false, false, true)
        }
        return ((session[kCGSessionLoginDoneKey as String] as? NSNumber)?.boolValue == true,
                (session[kCGSessionOnConsoleKey as String] as? NSNumber)?.boolValue == true,
                (session["CGSSessionScreenIsLocked"] as? NSNumber)?.boolValue == true)
    }
}

#if !ERHAI_SIMULATED
// Match the GETTER used by erhai-osk.m:98-117. The keyboard never links or
// calls the setter, stops the system agent, or changes any accessibility setting.
enum SystemKeyboard {
    private typealias Getter = @convention(c) () -> UInt8
    private static func load(_ name: String) -> Getter? {
        for path in [
            "/System/Library/PrivateFrameworks/UniversalAccess.framework/Frameworks/UniversalAccessCore.framework/UniversalAccessCore",
            "/System/Library/PrivateFrameworks/UniversalAccess.framework/UniversalAccess",
            "/usr/lib/libUniversalAccess.dylib"
        ] {
            guard let handle = dlopen(path, RTLD_LAZY | RTLD_LOCAL) else { continue }
            if let symbol = dlsym(handle, name) {
                return unsafeBitCast(symbol, to: Getter.self)
            }
            dlclose(handle)
        }
        return nil
    }
    private static let getter = load("UAVirtualKeyboardIsEnabled")
    private static let switchControl = load("UASwitchControlIsEnabled")
    static var enabled: Bool? { getter.map { $0() != 0 || (switchControl?() ?? 0) != 0 } }
}
#endif

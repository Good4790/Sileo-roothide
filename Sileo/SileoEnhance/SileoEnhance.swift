//
//  SileoEnhance.swift
//  Sileo
//
//  合并进来的增强开关：总开关 + 四个子功能。
//  总开关关闭时，四个子功能全部不生效（联动）。
//

import Foundation

enum SileoEnhance {

    // MARK: - Keys

    static let masterKey = "SileoEnhanceMaster"
    static let logChineseKey = "SileoEnhanceLogChinese"
    static let hideArchWarningKey = "SileoEnhanceHideArchWarning"
    static let dpkgFixKey = "SileoEnhanceDpkgFix"
    static let archIndicatorKey = "SileoEnhanceArchIndicator"

    /// 任一开关变化时发出，界面收到后刷新自己。
    static let changed = Notification.Name("SileoEnhanceChanged")

    // MARK: - State

    static var masterEnabled: Bool {
        bool(forKey: masterKey, fallback: true)
    }

    /// 子功能是否生效：总开关关掉时一律视为关闭。
    static func isOn(_ key: String) -> Bool {
        guard masterEnabled else { return false }
        return bool(forKey: key, fallback: true)
    }

    static var logChineseEnabled: Bool { isOn(logChineseKey) }
    static var hideArchWarningEnabled: Bool { isOn(hideArchWarningKey) }
    static var dpkgFixEnabled: Bool { isOn(dpkgFixKey) }
    static var archIndicatorEnabled: Bool { isOn(archIndicatorKey) }

    // MARK: - Helper

    /// 不依赖 Evander 的 fallback 读取，首次运行取默认值。
    static func bool(forKey key: String, fallback: Bool) -> Bool {
        guard let value = UserDefaults.standard.object(forKey: key) else { return fallback }
        if let number = value as? NSNumber { return number.boolValue }
        if let boolValue = value as? Bool { return boolValue }
        return fallback
    }

    static func write(_ value: Bool, forKey key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }

    /// 开关落地后统一广播，方便列表/日志页即时响应。
    static func broadcastChange() {
        NotificationCenter.default.post(name: SileoEnhance.changed, object: nil)
    }
}

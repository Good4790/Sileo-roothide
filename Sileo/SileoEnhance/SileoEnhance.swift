//
//  SileoEnhance.swift
//  Sileo
//
//  合并进来的四个增强开关。没有总开关了：每个功能各自独立生效。
//

import Foundation

enum SileoEnhance {

    // MARK: - Keys

    static let logChineseKey = "SileoEnhanceLogChinese"
    static let hideArchWarningKey = "SileoEnhanceHideArchWarning"
    static let dpkgFixKey = "SileoEnhanceDpkgFix"
    static let archIndicatorKey = "SileoEnhanceArchIndicator"

    /// 任一开关变化时发出，界面收到后刷新自己。
    static let changed = Notification.Name("SileoEnhanceChanged")

    // MARK: - State

    static var logChineseEnabled: Bool { bool(forKey: logChineseKey, fallback: true) }
    static var hideArchWarningEnabled: Bool { bool(forKey: hideArchWarningKey, fallback: true) }
    static var dpkgFixEnabled: Bool { bool(forKey: dpkgFixKey, fallback: true) }
    static var archIndicatorEnabled: Bool { bool(forKey: archIndicatorKey, fallback: true) }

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

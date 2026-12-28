//
//  ArchIndicator.swift
//  Sileo
//
//  由 ArchIndicator架构指示器.m 移植：在插件图标左侧画一条 3×20pt 的
//  彩色竖条，颜色代表 deb 的架构。
//
//  arm64e -> 绿 / arm64 -> 蓝 / arm(32位) -> 橙 / all -> 灰 / 其它 隐藏
//

import UIKit

enum ArchIndicator {

    static let barWidth: CGFloat = 3
    static let barHeight: CGFloat = 20
    static let barGap: CGFloat = 4

    /// 从 Package.architecture 取颜色；不认识的架构返回 nil（不画）。
    static func color(for architecture: String?) -> UIColor? {
        guard let architecture = architecture?.lowercased(), !architecture.isEmpty else {
            return nil
        }
        // 组合架构取“最强”的那个，顺序不能反。
        if architecture.contains("arm64e") { return .systemGreen }
        if architecture.contains("arm64") { return .systemBlue }
        if architecture.contains("all") || architecture.contains("any") { return .systemGray }
        if architecture.contains("arm") { return .systemOrange }
        if architecture.contains("rootless") { return .systemPurple }
        return nil
    }
}

/// 图标左边的竖条。放在 cell 的 contentView 里，跟着图标位置走。
final class ArchitectureIndicatorView: UIView {

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        layer.cornerRadius = 1.5
        layer.cornerCurve = .continuous
        layer.name = "ArchIndicatorPatch"
        isHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// 返回是否显示。
    @discardableResult
    func apply(architecture: String?) -> Bool {
        // 还没挂进视图树时不画，避免在 cell 复用的中间状态里操作它。
        guard superview != nil, SileoEnhance.archIndicatorEnabled,
              let color = ArchIndicator.color(for: architecture) else {
            setBarHidden(true)
            return false
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backgroundColor = color
        CATransaction.commit()
        setBarHidden(false)
        return true
    }

    /// 状态没变就不发 setHidden，减少对已失效视图发消息的机会。
    private func setBarHidden(_ hidden: Bool) {
        guard isHidden != hidden else { return }
        isHidden = hidden
    }

    /// 贴在图标左侧：图标 minX 再往左让出 barGap + barWidth。
    func attach(to iconView: UIView?) {
        guard superview != nil, let iconView = iconView, iconView.bounds.width > 0, !isHidden else { return }
        frame = CGRect(x: iconView.frame.minX - ArchIndicator.barGap - ArchIndicator.barWidth,
                       y: iconView.frame.midY - ArchIndicator.barHeight / 2,
                       width: ArchIndicator.barWidth,
                       height: ArchIndicator.barHeight)
    }
}

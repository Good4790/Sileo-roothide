//
//  DepictionTabView.swift
//  Sileo
//
//  Created by CoolStar on 7/6/19.
//  Copyright © 2022 Sileo Team. All rights reserved.
//

import Foundation
import Evander

class DepictionTabView: DepictionBaseView, DepictionTabControlContainer {
    var tabViews: [DepictionTabControl] = []
    var tabContentViews: [DepictionBaseView] = []

    var tabView: UIView?
    var tabViewSeparator: UIView?
    var tabViewHighlight: UIView?

    required init?(dictionary: [String: Any], viewController: UIViewController, tintColor: UIColor, isActionable: Bool) {
        guard let tabs = dictionary["tabs"] as? [[String: Any]] else {
            return nil
        }

        for tab in tabs {
            guard (tab["tabname"] as? String) != nil else {
                return nil
            }
            guard (tab["class"] as? String) != nil else {
                return nil
            }
        }

        super.init(dictionary: dictionary, viewController: viewController, tintColor: tintColor, isActionable: isActionable)
        tabView = UIView(frame: .zero)
        addSubview(tabView!)

        for tab in tabs {
            guard let tabName = tab["tabname"] as? String else {
                continue
            }

            let tabControl = DepictionTabControl(text: tabName)

            if let view = DepictionBaseView.view(dictionary: tab, viewController: viewController, tintColor: tintColor, isActionable: isActionable) {
                tabViews.append(tabControl)
                tabView?.addSubview(tabControl)
                tabContentViews.append(view)
            }
        }

        if tabViews.count == 0 {
            return nil
        }

        tabViewSeparator = UIView(frame: .zero)
        tabViewSeparator?.backgroundColor = .sileoSeparatorColor
        
        weak var weakSelf = self
        NotificationCenter.default.addObserver(weakSelf as Any,
                                               selector: #selector(updateSileoColors),
                                               name: SileoThemeManager.sileoChangedThemeNotification,
                                               object: nil)
        
        tabView?.addSubview(tabViewSeparator!)

        tabViewHighlight = UIView(frame: .zero)
        tabView?.addSubview(tabViewHighlight!)

        activeTab = 0
    }

    required public init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        tabView?.frame = CGRect(origin: .zero, size: CGSize(width: self.bounds.width, height: 40))
        tabView?.accessibilityTraits = .tabBar

        let activeTab = tabViews[self.activeTab]
        activeTab.highlighted = true

        let activeTabContent = tabContentViews[self.activeTab]
        self.addSubview(activeTabContent)

        let tabCount = CGFloat(tabViews.count)

        var x = CGFloat(0)
        for tabControl in tabViews {
            tabControl.frame = CGRect(x: x, y: 0, width: self.bounds.width/tabCount, height: 40)
            x += tabControl.frame.width

            if tabControl != activeTab {
                tabControl.highlighted = false
            }
        }

        for tabContent in tabContentViews where tabContent != activeTabContent && self.subviews.contains(tabContent) {
            tabContent.removeFromSuperview()
        }

        let highlightWidth = activeTab.textWidth() + 6
        tabViewHighlight?.backgroundColor = self.tintColor

        tabViewSeparator?.frame = CGRect(x: 0, y: 39, width: self.bounds.width, height: 1)
        tabViewHighlight?.frame = CGRect(x: activeTab.frame.minX + (activeTab.frame.width - highlightWidth)/2.0,
                                         y: 38.0,
                                         width: highlightWidth,
                                         height: 2)
        // 只关掉这次自身排版里的隐式动画。以前用的是全局 setAnimationsEnabled(false)，
        // 会把同一帧里外面正在跑的动画（切 tab 的过渡、下拉关闭）一起掐掉。
        UIView.performWithoutAnimation {
            activeTabContent.frame = CGRect(x: 0, y: 40, width: self.bounds.width, height: activeTabContent.depictionHeight(width: self.bounds.width))
            activeTabContent.layoutSubviews()
        }

    }

    func tabTapped(_ tab: DepictionTabControl) {
        let index = self.tabViews.firstIndex(of: tab) ?? 0
        guard index != self.activeTab, self.tabContentViews.indices.contains(index) else { return }
        // 内容在布局里是硬切的，直接换页会“啪”一下。新页淡入 0.2 秒、
        // 高度在同一个动画块里补间，切换就有了连贯感。
        self.activeTab = index
        let content = self.tabContentViews[index]
        content.alpha = 0
        FRUIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut, .allowUserInteraction], animations: {
            content.alpha = 1
            self.superview?.layoutIfNeeded()
        }, completion: nil)
    }

    var activeTab: Int = 0 {
        didSet {
            self.subviewHeightChanged()
        }
    }

    override func subviewHeightChanged() {
        self.layoutSubviews()
        super.subviewHeightChanged()
    }

    override func depictionHeight(width: CGFloat) -> CGFloat {
        var height = CGFloat(40)

        let depictionView = tabContentViews[activeTab]
        height += depictionView.depictionHeight(width: width)
        return height
    }
    
    @objc func updateSileoColors() {
        tabViewSeparator?.backgroundColor = .sileoSeparatorColor
    }
    
    override var isHighlighted: Bool {
        didSet {
            if isActionable {
                for view in tabContentViews {
                    view.isHighlighted = self.isHighlighted
                }
            }
        }
    }
}

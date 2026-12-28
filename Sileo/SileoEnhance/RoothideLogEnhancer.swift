//
//  RoothideLogEnhancer.swift
//  Sileo
//
//  由 Sileo_Zh.dylib（com.aptzh 1.3-3）的汉化表整理而来。
//  Sileo 自带 APTLogTranslator 已经覆盖大部分 apt / dpkg 句式，这里只补
//  它没有覆盖的 RootHide 专有句子与 dpkg status 解析告警，避免重复翻译。
//
//  同时提供“黄字拦截”：把“找不到可用架构”这类警告行直接丢掉，
//  对应 SileoWarningBlockX.dylib 的行为。
//

import Foundation

enum RoothideLogEnhancer {

    // MARK: - 补漏翻译表

    /// (正则, 替换模板)。模板里的 $1、$2 对应正则的捕获组。
    private static let table: [(String, String)] = [
        ("Not Updated", "未适配"),
        ("\\bConvert\\b", "转换"),
        ("You can contact the developer of this package to update it for roothide, or you can try to convert it via roothide Patcher\\.", "你可以联系该插件开发者适配RootHide，或者使用RootHide Patcher工具转换该插件。"),
        ("resign app:", "重签名应用："),
        ("Updating Icon Cache", "正在更新图标缓存"),
        ("updating preload in", "正在更新预加载缓存至"),
        ("Didn't find availab?ile architectures in Optional\\(\\\"([^\\\"]+)\\\"\\)", "在可选的（“$1”）中找不到可用的架构"),
        ("Didn't find availab?ile architectures in ([^:]+) : (.+)", "在 $1 中找不到可用的架构：$2"),
        ("dpkg: warning: parsing file '([^']+)' near line (\\d+)", "dpkg：警告：解析文件 '$1' 行 $2"),
        ("missing 'Maintainer' field", "缺少“维护者(Maintainer)”字段"),
        ("missing 'Description' field", "缺少“描述(Description)”字段"),
        ("Uninstall Identifiers Mismatch", "卸载标识符不匹配，无法正常卸载该插件"),
        ("APT was unable to find this package\\.", "未找到该软件包，请尝试刷新软件源"),
        ("Unknown error occurred", "发生了一个未知错误。"),
        ("Your Sileo install is incomplete\\. Please reinstall", "Sileo安装损坏，请重装"),
        ("dpkg-deb: error: paste subprocess was killed by signal \\((Broken pipe: (\\d+))\\)", "dpkg-deb错误：粘贴子进程被信号终止（$2）"),
        ("error creating directory '\\./Library/MobileSubstrate': Read-only file system", "创建目录失败 './Library/MobileSubstrate'：文件系统只读，该 deb 可能为 arm 架构"),
        ("Read-only file system", "文件系统只读"),
        ("dpkg was interrupted", "dpkg进程中断，请执行 dpkg --configure -a 修复"),
        ("Selecting previously unselected package", "选中之前未选中的软件包"),
        ("dpkg: error processing archive", "dpkg：处理压缩包时出错"),
        ("Sub-process /usr/bin/dpkg returned an error code", "dpkg子进程返回错误代码"),
        ("Errors were encountered while processing:", "处理过程中遇到错误："),
        ("Processing triggers for", "正在处理触发器："),
        ("dpkg: warning: while removing ([^,]+), directory '([^']+)' not empty so not removed", "dpkg：警告：卸载 $1 时，目录 '$2' 不为空因此未删除"),
        ("Invalid GPG signature at", "GPG签名无效，软件源不可信"),
        ("Could not parse release file", "Release文件解析失败"),
        ("Could not find release file for", "未找到该软件源的Release发布文件"),
        ("Internal Error: Blank Request sent for packages", "内部错误：无软件包操作请求"),
    ]

    /// 长句式先匹配，避免 "Warning" 抢先吃掉 "Warning: xxx"。
    private static let rules: [(NSRegularExpression, String)] = {
        var compiled: [(NSRegularExpression, String)] = []
        for (pattern, template) in table.sorted(by: { $0.0.count > $1.0.count }) {
            guard let regex = try? NSRegularExpression(pattern: pattern) else {
                NSLog("SileoLog: SileoEnhance bad pattern \(pattern)")
                continue
            }
            compiled.append((regex, template))
        }
        return compiled
    }()

    private static let cacheLock = NSLock()
    private static var lineCache: [String: String] = [:]

    /// 逐行补漏翻译。带缓存，日志里同样的行只算一次。
    static func translate(_ line: String) -> String {
        guard SileoEnhance.logChineseEnabled, !line.isEmpty else { return line }

        cacheLock.lock()
        if let cached = lineCache[line] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        var text = line
        for (regex, template) in rules {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
        }

        cacheLock.lock()
        if lineCache.count > 4096 { lineCache.removeAll(keepingCapacity: true) }
        lineCache[line] = text
        cacheLock.unlock()
        return text
    }

    static func translateMultiline(_ text: String) -> String {
        guard SileoEnhance.logChineseEnabled, !text.isEmpty else { return text }
        return text.components(separatedBy: "\n").map { translate($0) }.joined(separator: "\n")
    }

    // MARK: - 黄字拦截

    /// 需要整行丢弃的警告：架构不匹配（中英文两种写法都拦）。
    private static let dropPatterns: [NSRegularExpression] = {
        let raw = [
            "Didn'?t find availab\\w* architectures",
            "找不到可用(?:的)?架构",
            "发布文件里没有可用架构",
            "发布文件里没有架构信息"
        ]
        return raw.compactMap { try? NSRegularExpression(pattern: $0) }
    }()

    static func shouldDrop(_ line: String) -> Bool {
        guard SileoEnhance.hideArchWarningEnabled, !line.isEmpty else { return false }
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        for regex in dropPatterns where regex.firstMatch(in: line, options: [], range: range) != nil {
            return true
        }
        return false
    }

    /// 日志输出回调里用：按行过滤 + 补漏翻译；整块都被拦掉时返回 nil。
    static func process(_ chunk: String) -> String? {
        guard !chunk.isEmpty else { return chunk }
        var kept: [String] = []
        for line in chunk.components(separatedBy: "\n") where !shouldDrop(line) {
            kept.append(translate(line))
        }
        let joined = kept.joined(separator: "\n")
        if joined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !chunk.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return nil
        }
        return joined
    }

    /// 多行纯文本（源刷新错误页）用：过滤 + 补漏翻译。
    static func processMultiline(_ text: String) -> String {
        guard SileoEnhance.logChineseEnabled else { return text }
        let lines = text.components(separatedBy: "\n")
        let kept = lines.filter { !shouldDrop($0) }
        return kept.map { translate($0) }.joined(separator: "\n")
    }

    /// 富文本版本：按行保留原有属性，只替换文字内容。
    static func processAttributed(_ source: NSAttributedString) -> NSAttributedString {
        guard SileoEnhance.logChineseEnabled else { return source }
        let text = source.string
        guard !text.isEmpty else { return source }

        let result = NSMutableAttributedString()
        let nsText = text as NSString
        var location = 0
        while location < nsText.length {
            let lineRange = nsText.lineRange(for: NSRange(location: location, length: 0))
            let line = nsText.substring(with: lineRange)
            let bareLine = line.hasSuffix("\n") ? String(line.dropLast()) : line
            if !shouldDrop(bareLine) {
                let attributes: [NSAttributedString.Key: Any]
                if lineRange.length > 0, lineRange.location < source.length {
                    attributes = source.attributes(at: lineRange.location, effectiveRange: nil)
                } else {
                    attributes = [:]
                }
                result.append(NSAttributedString(string: translate(bareLine), attributes: attributes))
                if line.hasSuffix("\n") {
                    result.append(NSAttributedString(string: "\n", attributes: attributes))
                }
            } else if line.hasSuffix("\n") {
                // 整行丢掉时保留换行，避免两段日志粘在一起。
                let attributes: [NSAttributedString.Key: Any] = lineRange.location < source.length
                    ? source.attributes(at: lineRange.location, effectiveRange: nil) : [:]
                result.append(NSAttributedString(string: "\n", attributes: attributes))
            }
            location = lineRange.location + lineRange.length
        }
        return result
    }

    // MARK: - dpkg 字段缺失检测

    /// 日志里出现“缺少 Maintainer / Description”时用来触发自动修补。
    static func logNeedsDpkgFix(_ text: String) -> Bool {
        text.contains("missing 'Maintainer' field")
            || text.contains("missing 'Description' field")
            || text.contains("缺少“维护者(Maintainer)”字段")
            || text.contains("缺少“描述(Description)”字段")
    }
}

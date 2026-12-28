//
//  DpkgFieldFixer.swift
//  Sileo
//
//  由 dpkg-fill 0.3.4（com.nan）的 Shell 脚本改成原生实现：
//  dpkg 数据库里某些软件包缺少 Maintainer / Description 字段时，
//  dpkg 会一直打印 “missing 'Maintainer' field”，这里直接把它们补上。
//
//  与脚本一致：缺失哪个补哪个，插入在 Package: 行之后；
//  补之前先备份 status，补完回读校验。
//  写入需要 root，走 Sileo 自带的 root 通道（不需要另外装脚本）。
//

import Foundation

enum DpkgFieldFixer {

    struct Outcome {
        let succeeded: Bool
        let fixedCount: Int
        let message: String
    }

    /// 与 dpkg-fill 脚本里的填充值保持一致，尽量不改变已有数据。
    static let maintainerFill = "Maintainer: someone"
    static let descriptionFill = "Description: An awesome MobileSubstrate tweak"

    static var statusURL: URL {
        CommandPath.dpkgDir.appendingPathComponent("status")
    }

    // MARK: - 对外入口

    /// 在后台线程修补，回调回主线程。
    static func repair(completion: @escaping (Outcome) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let outcome = performRepair()
            DispatchQueue.main.async { completion(outcome) }
        }
    }

    // MARK: - 主流程

    private static func performRepair() -> Outcome {
        let statusPath = statusURL.path
        guard let original = readText(at: statusPath) else {
            return Outcome(succeeded: false, fixedCount: 0,
                           message: "读不到 \(statusPath)")
        }

        let patched = patch(original)
        guard patched.count > 0 else {
            return Outcome(succeeded: true, fixedCount: 0, message: "没有缺少字段的软件包")
        }

        // 先落临时文件，再由 root 覆盖回数据库。
        let tempPath = NSTemporaryDirectory() + "sileo-dpkg-status.new"
        do {
            try patched.text.write(toFile: tempPath, atomically: true, encoding: .utf8)
        } catch {
            return Outcome(succeeded: false, fixedCount: 0, message: "临时文件写入失败：\(error.localizedDescription)")
        }

        let backupPath = statusPath + ".sileo-enhance.bak"
        _ = rootRun([rooted("/bin/cp"), "-p", rooted(statusPath), rooted(backupPath)])
        _ = rootRun([rooted("/bin/cp"), "-p", tempPath, rooted(statusPath)])
        _ = rootRun([rooted("/bin/chown"), "0:0", rooted(statusPath)])
        _ = rootRun([rooted("/bin/chmod"), "0644", rooted(statusPath)])

        // 回读校验：新内容必须真的落盘，否则再试一次 roothide 下的 /rootfs 前缀。
        if let readBack = readText(at: statusPath), readBack == patched.text {
            try? FileManager.default.removeItem(atPath: tempPath)
            return Outcome(succeeded: true, fixedCount: patched.count,
                           message: "已修补 \(patched.count) 个软件包")
        }

        let retrySource = tempPath
        let retryTarget = "/rootfs" + statusPath
        _ = rootRun(["/bin/cp", "-p", retrySource, retryTarget])
        if let readBack = readText(at: statusPath), readBack == patched.text {
            try? FileManager.default.removeItem(atPath: tempPath)
            return Outcome(succeeded: true, fixedCount: patched.count,
                           message: "已修补 \(patched.count) 个软件包")
        }

        return Outcome(succeeded: false, fixedCount: 0,
                       message: "写入 dpkg 数据库失败（需要 root 权限）")
    }

    // MARK: - 文本处理

    /// 逐段（stanza）扫描，缺字段就插到 Package: 行后面。
    static func patch(_ content: String) -> (text: String, count: Int) {
        var output: [String] = []
        var stanza: [String] = []
        var fixedCount = 0

        func flushStanza() {
            guard !stanza.isEmpty else { return }
            if let packageIndex = stanza.firstIndex(where: { $0.hasPrefix("Package:") }) {
                let hasMaintainer = stanza.contains { $0.hasPrefix("Maintainer:") }
                let hasDescription = stanza.contains { $0.hasPrefix("Description:") }

                var inserts: [String] = []
                if !hasMaintainer { inserts.append(maintainerFill) }
                if !hasDescription { inserts.append(descriptionFill) }
                if !inserts.isEmpty {
                    stanza.insert(contentsOf: inserts, at: packageIndex + 1)
                    fixedCount += 1
                }
            }
            output.append(contentsOf: stanza)
            stanza.removeAll(keepingCapacity: true)
        }

        for line in content.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                flushStanza()
                output.append(line)
            } else {
                stanza.append(line)
            }
        }
        flushStanza()

        return (output.joined(separator: "\n"), fixedCount)
    }

    // MARK: - IO 帮手

    private static func readText(at path: String) -> String? {
        if let text = try? String(contentsOfFile: path, encoding: .utf8) {
            return text
        }
        // 权限不允许时走 root 读一次。
        let result = rootRun([rooted("/bin/cat"), rooted(path)])
        guard result.0 == 0, !result.1.isEmpty else { return nil }
        return result.1
    }

    @discardableResult
    private static func rootRun(_ args: [String]) -> (Int, String, String) {
        guard !args.isEmpty else { return (-1, "", "") }
        return spawnAsRoot(args: args)
    }

    /// roothide 下 root 侧看到的路径前缀。
    private static func rooted(_ path: String) -> String {
        if Bootstrap.roothide { return "/rootfs" + path }
        return path
    }
}

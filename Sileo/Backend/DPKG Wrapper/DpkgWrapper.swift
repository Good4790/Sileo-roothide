//
//  DpkgWrapper.swift
//  Anemone
//
//  Created by CoolStar on 6/23/19.
//  Copyright © 2022 Sileo Team. All rights reserved.
//

import Foundation

enum pkgwant: String {
    case unknown = "unknown"
    case install = "install"
    case hold = "hold"
    case deinstall = "deinstall"
    case purge = "purge"
    case sentinel
}

enum pkgeflag: String {
    case ok = "ok"
    case reinstreq = "reinstreq"
}

enum pkgstatus: String {
    case notinstalled = "not-installed"
    case configfiles = "config-files"
    case halfinstalled = "half-installed"
    case unpacked = "unpacked" /*You might want to run 'apt --fix-broken install' to correct these.
                                The following packages have unmet dependencies:
                                 rootless-compat : Depends: com.roothide.patchloader (>= 0.0.4) but it is not going to be installed
                                E: Unmet dependencies. Try 'apt --fix-broken install' with no packages (or specify a solution).*/
    case halfconfigured = "half-configured"
    case triggersawaited = "triggers-awaited"
    case triggerspending = "triggers-pending"
    case installed = "installed"
}

enum pkgpriority: String {
    case required = "required"
    case important = "important"
    case standard = "standard"
    case optional = "optional"
    case extra = "extra"
    case other
    case unknown = "unknown"
    case unset
}

class DpkgWrapper {

    /// 判断 dpkg 是否真的处在“未完成”状态。
    ///
    /// 只看 `/var/lib/dpkg/updates/` 里有没有数字文件是不够的：安装意外中断后，
    /// 用户手动把这些坏包从 status / status-old 里删掉，日志文件却还留在原地，
    /// 于是每次启动都会被当成“被中断”，弹出没有按钮的修复弹窗把整个 App 卡住。
    /// 所以这里逐份读日志，只认那些仍然指向当前 status 里真实软件包的条目，
    /// 剩下的孤儿日志挪到旁边留档，不再触发修复。
    public class func dpkgInterrupted() -> Bool {
        let updatesDir = CommandPath.dpkgDir.appendingPathComponent("updates/")
        guard let contents = try? FileManager.default.contentsOfDirectory(atPath: updatesDir.absoluteURL.path) else {
            return false
        }
        let journals = contents.filter { !$0.isEmpty && CharacterSet.decimalDigits.isSuperset(of: CharacterSet(charactersIn: $0)) }
        guard !journals.isEmpty else { return false }

        let installed = PackageListManager.shared.installedPackages
        var live = false
        var stale: [String] = []
        for file in journals {
            let path = updatesDir.appendingPathComponent(file).path
            guard let data = FileManager.default.contents(atPath: path),
                  let text = String(data: data, encoding: .utf8) else {
                // 读不了就先当作还在处理，交给 dpkg --configure -a 判断，绝不误删。
                live = true
                continue
            }
            let names = text.components(separatedBy: "\n").compactMap { line -> String? in
                guard line.hasPrefix("Package:") else { return nil }
                let value = line.replacingOccurrences(of: "Package:", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return value.isEmpty ? nil : value
            }
            if names.isEmpty {
                // 空日志没有任何待做的事，也不会被 dpkg 用上。
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { stale.append(file) }
                continue
            }
            if names.contains(where: { installed[$0] != nil }) {
                live = true
            } else {
                stale.append(file)
            }
        }
        if !stale.isEmpty { quarantineStaleJournals(stale, in: updatesDir) }
        return live
    }

    /// 把指向已删除软件包的 dpkg 日志挪到 `<dpkg>/` 下的备份目录，原样保留可回滚。
    private class func quarantineStaleJournals(_ files: [String], in updatesDir: URL) {
        let backupDir = CommandPath.dpkgDir.appendingPathComponent(".sileo-stale-journals").path
        _ = spawnAsRoot(args: ["/bin/mkdir", "-p", backupDir])
        for file in files {
            let source = updatesDir.appendingPathComponent(file).path
            let target = backupDir + "/" + file
            var result = spawnAsRoot(args: ["/bin/mv", "-f", source, target])
            if result.0 != 0 {
                result = spawnAsRoot(args: ["/usr/bin/mv", "-f", source, target])
            }
            NSLog("SileoLog: SileoEnhance stale dpkg journal \(file) quarantined (status=\(result.0))")
        }
    }
 
    public static var architecture: DPKGArchitecture = {
        #if arch(x86_64) && !targetEnvironment(simulator)
        let defaultArchitectures: DPKGArchitecture = DPKGArchitecture(primary: .intel, foreign: [])
        #elseif arch(arm64) && os(macOS) && !targetEnvironment(simulator)
        let defaultArchitectures: DPKGArchitecture = DPKGArchitecture(primary: .applesilicon, foreign: [])
        #else
        let defaultArchitectures: DPKGArchitecture
        if Bootstrap.roothide {
            defaultArchitectures = DPKGArchitecture(primary: .roothide, foreign: [.rootless])
        } else if Bootstrap.rootless {
                defaultArchitectures = DPKGArchitecture(primary: .rootless, foreign: [])
        } else {
            defaultArchitectures = DPKGArchitecture(primary: .rootful, foreign: [])
        }
        NSLog("SileoLog: defaultArch=\(defaultArchitectures.primary.rawValue)")
        #endif
        #if targetEnvironment(simulator) || TARGET_SANDBOX
        print("Default Archs: \(defaultArchitectures)")
        return defaultArchitectures
        #else
        
        // Keep roothide's compatibility architecture policy; query native dpkg elsewhere.
        if Bootstrap.roothide { return defaultArchitectures }
        
        let (localStatus, localArchs, _) = spawn(command: CommandPath.dpkg, args: ["dpkg", "--print-architecture"])
        guard localStatus == 0 else {
            return defaultArchitectures
        }
        let primary = localArchs.replacingOccurrences(of: "\n", with: "").replacingOccurrences(of: " ", with: "").lowercased()
        guard let arch = DPKGArchitecture.Architecture(rawValue: primary) else {
            return defaultArchitectures
        }
        let (foreignStatus, foreignArchs, _) = spawn(command: CommandPath.dpkg, args: ["dpkg", "--print-foreign-architectures"])
        guard foreignStatus == 0 else {
            return defaultArchitectures
        }
        let foreignSet = foreignArchs.replacingOccurrences(of: " ", with: "").lowercased().components(separatedBy: "\n")
        var _foreign = Set<DPKGArchitecture.Architecture>()
        for component in foreignSet {
            if let arch = DPKGArchitecture.Architecture(rawValue: component) {
                _foreign.insert(arch)
            }
        }
        if Bootstrap.roothide {
            _foreign.insert(DPKGArchitecture.Architecture.rootless)
        }
        return DPKGArchitecture(primary: arch, foreign: _foreign)
        #endif
    }()
    
    public class func isVersion(_ version: String, greaterThan: String) -> Bool {
        compareVersion(version, Int32(version.count + 1), greaterThan, Int32(greaterThan.count + 1)) > 0
    }
    
    public class func getValues(statusField: String?, wantInfo : inout pkgwant, eFlag : inout pkgeflag, pkgStatus : inout pkgstatus) -> Bool {
        guard let statusParts = statusField?.components(separatedBy: CharacterSet(charactersIn: " ")) else {
            return false
        }
        if statusParts.count < 3 {
            return false
        }
        wantInfo = .unknown
        if let wantValue = pkgwant(rawValue: statusParts[0]) {
            wantInfo = wantValue
        }
        if let eflagValue = pkgeflag(rawValue: statusParts[1]) {
            eFlag = eflagValue
        }
        if let statusValue = pkgstatus(rawValue: statusParts[2]) {
            pkgStatus = statusValue
        }
        return true
    }
    
    // Not-installed packages have no dpkg status entry, so ask apt-mark whether they are held
    public class func isIgnoringUpdates(package: String) -> Bool {
        let (status, stdout, _) = spawnAsRoot(args: [CommandPath.aptmark, "-oDir::State::lists=", "showhold", package])
        return status == 0 && stdout.split(separator: "\n").contains { $0.trimmingCharacters(in: .whitespaces) == package }
    }

    public class func ignoreUpdates(_ ignoreUpdates: Bool, package: String) throws {
        let ignoreCommand = ignoreUpdates ? "hold" : "unhold"
        let command = [CommandPath.aptmark, "-oDir::State::lists=", "\(ignoreCommand)", "\(package)"]
        let (status,stdout,stderr) = spawnAsRoot(args: command)
        if status != 0 {
            throw NSError(domain: "Sileo.Apt", code: 0, userInfo: ["Description": "apt-mark return \(status)\n\(stdout)\n\(stderr)"])
        }
    }
    
    public class func rawFields(packageURL: URL) throws -> String {
        guard packageURL.isFileURL else {
            throw NSError(domain: "Sileo.Dpkg", code: 3, userInfo: ["Description": "URL provided not a file url!"])
        }
        #if targetEnvironment(simulator) || TARGET_SANDBOX
        return """
        Package: bash
        Version: 4.4.18
        Architecture: iphoneos-arm
        Maintainer: CoolStar <coolstarorganization@gmail.com>
        Depends: grep, ncurses (>=6.1), sed, cy+cpu.arm64
        Section: Terminal_Support
        Priority: required
        Homepage: http://www.gnu.org/software/bash/
        Description: the best shell ever written by Brian Fox
        Name: Bourne-Again SHell
        """
        #else
        //the permission of control in some packages may be 000 so here we need run as root
        let (_, outputString, _) = spawn(command: CommandPath.dpkgdeb, args: ["dpkg-deb", "--field", rootfs("\(packageURL.path)")], root: true)
        return outputString
        #endif
    }
}

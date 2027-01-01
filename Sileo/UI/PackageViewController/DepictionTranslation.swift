import Foundation
import NaturalLanguage
import os

/// Only native depiction text fragments go to Apple system translation. Markup,
/// code, link destinations and the original repository data stay untouched.
enum DepictionTranslation {
    static let settingKey = "AutoTranslateDepictions"
    static let changed = Notification.Name(settingKey)
    static let defaultTarget = "zh-Hans"

    enum Mode: CaseIterable {
        case original, translated, compared

        var title: String {
            switch self {
            case .original: return String(localizationKey: "Depiction_Translation_Original")
            case .translated: return String(localizationKey: "Depiction_Translation_Translated")
            case .compared: return String(localizationKey: "Depiction_Translation_Compared")
            }
        }
    }

    struct Result {
        let translated: [String: Any]
        let incomplete: Bool
        /// 对照模式（原文/译文并排）是第二棵完整的视图树，
        /// 大多数时候用户只开普通译文，没必要每段翻译都白建一遍。
        var compared: [String: Any] { comparedBox.value }

        final class ComparedBox {
            private var stored: [String: Any]?
            private let build: () -> [String: Any]
            init(_ build: @escaping () -> [String: Any]) { self.build = build }
            var value: [String: Any] {
                if let stored = stored { return stored }
                let made = build()
                stored = made
                return made
            }
        }

        private let comparedBox: ComparedBox

        init(translated: [String: Any], compared: [String: Any], incomplete: Bool) {
            self.translated = translated
            self.incomplete = incomplete
            self.comparedBox = ComparedBox { compared }
        }

        init(translated: [String: Any], incomplete: Bool, compared build: @escaping () -> [String: Any]) {
            self.translated = translated
            self.incomplete = incomplete
            self.comparedBox = ComparedBox(build)
        }
    }
    private static let cache: NSCache<NSString, NSString> = {
        let cache = NSCache<NSString, NSString>()
        cache.countLimit = 4999
        return cache
    }()
    private static var knownPairs: [[String]]?
    private static let protectedInline = try! NSRegularExpression(pattern:
        #"https?://[^\s<>]+|&(?:#[0-9]+|#x[0-9A-Fa-f]+|[A-Za-z][A-Za-z0-9]+);|\\[[:punct:]]|[*_~]+|\|"#)
    private static let prefix = try! NSRegularExpression(pattern:
        #"^(?:[ \t]*)(?:(?:#{1,6}|>|[-+*]|[0-9]+[.)])[ \t]+)*"#)
    private static let fixedLine = try! NSRegularExpression(pattern:
        #"^\s*(?:\[[^\]]+\]:|<|[-=_*]{3,}\s*$|\|?(?:[ :|-]+)\|\s*$)"#)

    static var supportedPlatform: Bool {
#if targetEnvironment(macCatalyst) || targetEnvironment(simulator)
        return false
#else
        if #available(iOS 15.0, *) { return true }
        return false
#endif
    }

    static var isEnabled: Bool {
        supportedPlatform && UserDefaults.standard.bool(forKey: settingKey)
    }

    static func verify(_ completion: @escaping (Bool) -> Void) {
        availablePairs { pairs in
            completion(pairs?.contains(where: { $0.count == 2 && score($0[1], defaultTarget) > 0 }) == true)
        }
    }

    static func languages(choosingSource: Bool, source: String?, target: String,
                          completion: @escaping ([String]) -> Void) {
        availablePairs { pairs in
            let options = (pairs ?? []).compactMap { pair -> String? in
                guard pair.count == 2 else { return nil }
                if choosingSource {
                    return score(pair[1], target) > 0 ? pair[0] : nil
                }
                return source.map { score(pair[0], $0) > 0 } != false ? pair[1] : nil
            }
            completion(Set(options).sorted())
        }
    }

    static func languageName(_ identifier: String) -> String {
        Locale.current.localizedString(forIdentifier: identifier) ?? identifier
    }

    static func matchesLanguage(_ lhs: String, _ rhs: String) -> Bool {
        score(lhs, rhs) > 0
    }

    private static let pairsCacheKey = "SileoTranslatePairsCache"

    private static func loadDiskPairs() -> [[String]]? {
        guard let stored = UserDefaults.standard.array(forKey: pairsCacheKey) as? [[String]] else { return nil }
        let pairs = stored.filter { $0.count == 2 }
        return pairs.isEmpty ? nil : pairs
    }

    private static func saveDiskPairs(_ pairs: [[String]]) {
        guard !pairs.isEmpty else { return }
        UserDefaults.standard.set(pairs, forKey: pairsCacheKey)
    }

    /// 语言对问一次系统就够了：启动时预热已经拿到并落盘，
    /// 之后打开页面直接用缓存，绝不为了等一次查询把翻译卡住。
    private static func availablePairs(_ completion: @escaping ([[String]]?) -> Void) {
        if let pairs = knownPairs { completion(pairs); return }
        if let cached = loadDiskPairs() {
            knownPairs = cached
            completion(cached)
            SileoSystemTranslationPairs { pairs in
                guard let pairs = pairs, !pairs.isEmpty else { return }
                knownPairs = pairs
                saveDiskPairs(pairs)
            }
            return
        }
        SileoSystemTranslationPairs { pairs in
            if let pairs = pairs, !pairs.isEmpty {
                knownPairs = pairs
                saveDiskPairs(pairs)
            }
            completion(pairs)
        }
    }

    /// 提前拉起翻译会话，首个 depiction 页面就不用再等引擎初始化。
    static func warmUp() {
        guard supportedPlatform, isEnabled else { return }
        if let cached = loadDiskPairs() { knownPairs = cached }
        SileoWarmUpSystemTranslation()
    }

    private static func parts(_ identifier: String) -> Locale {
        Locale(identifier: Locale.canonicalIdentifier(from: identifier))
    }

    private static func script(of locale: Locale) -> String? {
        if let script = locale.scriptCode { return script }
        if locale.languageCode == "zh" {
            return ["TW", "HK", "MO"].contains(locale.regionCode ?? "") ? "Hant" : "Hans"
        }
        return nil
    }

    private static func score(_ actual: String, _ wanted: String) -> Int {
        let lhs = parts(actual), rhs = parts(wanted)
        guard let language = lhs.languageCode, language == rhs.languageCode else { return 0 }
        if let a = script(of: lhs), let b = script(of: rhs), a != b { return 0 }
        return lhs.identifier == rhs.identifier ? 2 : 1
    }

    private struct Piece {
        let text: String
        let source: String
    }

    /// How a translated answer has to be written back into its container.
    private enum Flavor {
        case plain, markdown, html
    }

    @available(iOS 15.0, *)
    private static let log = Logger(subsystem: "org.coolstar.SileoStore", category: "DepictionTranslation")

    /// One line per fragment the engine would not translate, so a page that
    /// stays partly English can be traced in the device log.
    @available(iOS 15.0, *)
    private static func failed(_ piece: Piece, pair: [String]?) {
        let line = "untranslated pair=\(pair?.joined(separator: ">") ?? "none") language=\(piece.source)"
        log.notice("\(line, privacy: .public)")
    }

    /// Owned by the page. All registration and explicit cancellation run on the main queue.
    final class Work {
        private var cancellations: [Int: () -> Void] = [:]
        private(set) var cancelled = false

        func register(_ key: Int, _ cancel: (() -> Void)?) {
            if cancelled { cancel?(); return }
            cancellations[key] = cancel
        }

        func cancel() {
            cancelled = true
            let pending = cancellations
            cancellations.removeAll()
            for cancel in pending.values { cancel() }
        }

        deinit {
            let pending = cancellations
            if !pending.isEmpty {
                DispatchQueue.main.async { for cancel in pending.values { cancel() } }
            }
        }
    }

    /// Keep original prose for failed fragments when system translation is unavailable.
    /// Stop submitting work when the request is no longer current. Hand translated
    /// text back through `progress` after processing a tab, without waiting for the
    /// rest of the page or subsequent retries.
    static func translate(_ depiction: [String: Any], source: String?, target: String,
                          work: Work, isCurrent pageIsCurrent: @escaping () -> Bool,
                          progress: ((Result) -> Void)? = nil, completion: @escaping (Result?, Bool) -> Void) {
        let isCurrent = { [weak work] in work?.cancelled == false && pageIsCurrent() }
        let register: (Int, (() -> Void)?) -> Void = { [weak work] key, cancel in
            if let work = work { work.register(key, cancel) } else { cancel?() }
        }
        guard isCurrent(), SileoSystemTranslationAvailable() else { completion(nil, true); return }
        var pieces = [Piece]()
        var pieceGroup = [Int]()
        var hasUnknownSource = false
        let placeholder = String(localizationKey: "Package_Changelogs_Unavailable")
        let noDescription = String(localizationKey: "Package_No_Description_Available")
        guard #available(iOS 15.0, *) else { completion(nil, true); return }
        let tabs = depictionGroups(depiction)
        // 收集片段和逐句识别语言是纯 CPU 活：一个长详情页有几十段，
        // 正则遍历加 NLLanguageRecognizer 如果全压在主线程上，页面第一帧会明显发顿。
        // 这一整段丢到后台，主线程只负责最后拿到结果开始发请求。
        DispatchQueue.global(qos: .userInitiated).async {
            let recognizer = NLLanguageRecognizer()
            func looksLikeLatinProse(_ text: String) -> Bool {
                var letters = 0
                for scalar in text.unicodeScalars {
                    if scalar.isASCII {
                        if CharacterSet.letters.contains(scalar) { letters += 1 }
                    } else if !CharacterSet.whitespacesAndNewlines.contains(scalar) {
                        return false
                    }
                }
                return letters >= 2
            }
            func detect(_ text: String) -> String? {
                recognizer.reset()
                recognizer.processString(text)
                guard let detected = recognizer.dominantLanguage, detected != .undetermined else {
                    return looksLikeLatinProse(text) ? "en" : nil
                }
                // 短句用更低的门槛，长段落仍要求 0.55，避免把混排的整段判错。
                let threshold: Double = text.count <= 60 ? 0.25 : 0.55
                let confidence = recognizer.languageHypotheses(withMaximum: 1)[detected, default: 0]
                if confidence >= threshold { return detected.rawValue }
                if looksLikeLatinProse(text) { return "en" }
                return detected.rawValue
            }
            var seen = Set<String>()
            var fragments = [String]()
            var fragmentGroup = [Int]()
            func collect(_ text: String, group: Int) -> String {
                if text.contains(where: \.isLetter), text != placeholder, text != noDescription,
                   seen.insert(text).inserted {
                    fragments.append(text)
                    fragmentGroup.append(group)
                }
                return text
            }
            for (index, tab) in tabs.enumerated() {
                _ = DepictionTranslation.rewrite(tab) { text, _ in collect(text, group: index) }
                // A tab's own button title sits outside its views.
                if let name = tab["tabname"] as? String, !name.isEmpty {
                    _ = DepictionTranslation.translateText(name) { collect($0, group: index) }
                }
            }
            let pageLanguage = source == nil ? detect(fragments.prefix(24).joined(separator: "\n")) : nil
            var collectedPieces = [Piece]()
            var collectedGroups = [Int]()
            var unknownSource = false
            for (index, text) in fragments.enumerated() {
                let detected = source ?? detect(text) ?? pageLanguage
                guard let detected = detected else { unknownSource = true; continue }
                guard !DepictionTranslation.matchesLanguage(detected, target) else { continue }
                // Do not use an English page-wide fallback to translate existing Chinese.
                let han = text.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) || (0x20000...0x323AF).contains($0.value) }
                if source == nil, DepictionTranslation.parts(target).languageCode == "zh",
                   DepictionTranslation.parts(detected).languageCode == "zh" || (han && detected != "ja" && detected != "ko") { continue }
                collectedPieces.append(Piece(text: text, source: detected))
                collectedGroups.append(fragmentGroup[index])
            }
            DispatchQueue.main.async {
                guard isCurrent() else { return }
                pieces = collectedPieces
                pieceGroup = collectedGroups
                hasUnknownSource = unknownSource
                guard !pieces.isEmpty else { completion(nil, hasUnknownSource); return }
                run()
            }
        }
        func run() {
            guard isCurrent() else { return }
            var resolvedPairs: [[String]]?
            var translations = [String: String]()
            var incomplete = hasUnknownSource
            func buildResult() -> Result {
                let replace: (String, Flavor) -> String = { text, flavor in
                    // A valid reply may intentionally leave a term unchanged.
                    // Preserve its exact markup and don't duplicate it in comparison mode.
                    guard let answer = translations[text], answer != text else { return text }
                    switch flavor {
                    case .plain: return answer
                    case .markdown: return escapeMarkdown(answer)
                    case .html: return escapeHTML(answer)
                    }
                }
                let translated = rewrite(depiction, replace: replace)
                // 对照树只在真的切到对照模式时才建，省掉一半重绘开销。
                return Result(translated: translated, incomplete: incomplete) {
                    rewrite(depiction, compared: true, replace: replace)
                }
            }
            func finish() {
                guard !translations.isEmpty else { completion(nil, incomplete); return }
                completion(buildResult(), incomplete)
            }
            // A paragraph the engine leaves empty is asked for again at the end,
            // when the session has warmed up: that is where most of the stray
            // untranslated lines on a long page come from.
            var queue = Array(pieces.indices)
            var position = 0
            var missed = [Int]()
            var retried = false
            var handedBack = -1
            var lastIndex = -1
            // 这个私有引擎会把“紧挨着”发出的请求直接丢掉，丢了就要等到超时，
            // 并行反而更慢、还漏句；所以保持一条一条发，靠预热和缓存提速。
            var inFlight = 0
            let maxInFlight = 1
            var complete: () -> Void = {}
            func carryOn() {
                guard isCurrent() else { return }
                while inFlight < maxInFlight {
                    guard position < queue.count else {
                        guard inFlight == 0 else { return }
                        if !retried, !missed.isEmpty {
                            retried = true
                            queue = missed
                            missed = []
                            position = 0
                            continue
                        }
                        finish()
                        return
                    }
                    let index = queue[position]
                    position += 1
                    if !retried, let progress = progress, lastIndex >= 0,
                       pieceGroup[index] != pieceGroup[lastIndex], handedBack != pieceGroup[lastIndex],
                       !translations.isEmpty {
                        handedBack = pieceGroup[lastIndex]
                        progress(buildResult())
                    }
                    lastIndex = index
                    let piece = pieces[index]
                    guard let pairs = resolvedPairs else {
                        availablePairs { pairs in
                            guard isCurrent() else { return }
                            resolvedPairs = pairs ?? []
                            position -= 1
                            carryOn()
                        }
                        return
                    }
                    let pair = pairs.filter { $0.count == 2 && score($0[0], piece.source) > 0 && score($0[1], target) > 0 }
                        .max { score($0[0], piece.source) * 4 + score($0[1], target) < score($1[0], piece.source) * 4 + score($1[1], target) }
                    guard let pair = pair else {
                        failed(piece, pair: nil)
                        incomplete = true
                        continue
                    }
                    let key = ("system:" + pair[0] + ">" + pair[1] + "\n" + piece.text) as NSString
                    if let answer = cache.object(forKey: key) {
                        translations[piece.text] = answer as String
                        continue
                    }
                    inFlight += 1
                    func record(_ translated: String) {
                        translations[piece.text] = translated
                        DispatchQueue.main.async { complete() }
                    }
                    func request(_ onlyOffline: Bool) {
                        guard isCurrent() else { return }
                        let cancel = SileoSystemTranslate(piece.text, pair[0], pair[1], onlyOffline) { answer in
                            register(0, nil)
                            guard isCurrent() else { return }
                            if let cleanAnswer = answer?.trimmingCharacters(in: .whitespacesAndNewlines),
                               !cleanAnswer.isEmpty {
                                cache.setObject(cleanAnswer as NSString, forKey: key)
                                record(cleanAnswer)
                            } else if !onlyOffline {
                                // This piece, not the rest of the page: one failure used to
                                // send every later fragment to an offline model that most
                                // devices do not have.
                                request(true)
                            } else {
                                failed(piece, pair: pair)
                                if retried { incomplete = true } else { missed.append(index) }
                                DispatchQueue.main.async { complete() }
                            }
                        }
                        register(0, cancel)
                    }
                    request(false)
                }
            }
            complete = {
                inFlight = max(0, inFlight - 1)
                carryOn()
            }
            carryOn()
        }
        run()
    }

    /// The tabs a depiction shows, so each one's text can be finished and drawn
    /// on its own; anything else is one group.
    private static func depictionGroups(_ depiction: [String: Any]) -> [[String: Any]] {
        if depiction["class"] as? String == "DepictionTabView",
           let tabs = depiction["tabs"] as? [[String: Any]], !tabs.isEmpty {
            return tabs
        }
        return [depiction]
    }

    private static func rewrite(_ depiction: [String: Any], compared: Bool = false,
                                replace: (String, Flavor) -> String) -> [String: Any] {
        var result = depiction
        switch depiction["class"] as? String {
        case "DepictionMarkdownView":
            if let markdown = depiction["markdown"] as? String {
                // useRawFormat carries HTML rather than Markdown, and the engine is
                // asked for the text between the tags only.
                let raw = depiction["useRawFormat"] as? Bool == true
                let translated: String
                if raw {
                    translated = rewriteHTML(markdown) { replace($0, .html) }
                } else {
                    translated = rewriteMarkdown(markdown) { replace($0, .markdown) }
                }
                if translated != markdown {
                    result["markdown"] = translated
                    if compared { return comparison(original: depiction, translated: result) }
                }
            }
        case "DepictionButtonView":
            // “Join Our Discord!” 这类按钮的标题就是纯文本，另外有些按钮里嵌标签视图。
            if let text = depiction["text"] as? String {
                let translated = translateText(text) { replace($0, .plain) }
                if translated != text {
                    result["text"] = translated
                    if compared { return comparison(original: depiction, translated: result) }
                }
            }
            if let view = depiction["view"] as? [String: Any] {
                result["view"] = rewrite(view, compared: compared, replace: replace)
            }
        case "DepictionTableTextView":
            // 左标题右内容，两半都是人话。
            if let title = depiction["title"] as? String {
                let translated = translateText(title) { replace($0, .plain) }
                if translated != title { result["title"] = translated }
            }
            if let text = depiction["text"] as? String {
                let translated = translateText(text) { replace($0, .plain) }
                if translated != text { result["text"] = translated }
            }
            if result["title"] as? String != depiction["title"] as? String ||
                result["text"] as? String != depiction["text"] as? String {
                if compared { return comparison(original: depiction, translated: result) }
            }
        case "DepictionLabelView":
            if let text = depiction["text"] as? String {
                let translated = translateText(text) { replace($0, .plain) }
                if translated != text {
                    result["text"] = translated
                    result["_sileoTranslatedLabel"] = true
                    if compared { return comparison(original: depiction, translated: result) }
                }
            }
        case "DepictionTabView":
            if let tabs = depiction["tabs"] as? [[String: Any]] {
                result["tabs"] = tabs.map { tab -> [String: Any] in
                    var copy = rewrite(tab, compared: compared, replace: replace)
                    // The tab button's own title is the only prose outside a view.
                    if let name = tab["tabname"] as? String, !name.isEmpty {
                        let translated = translateText(name) { replace($0, .plain) }
                        if translated != name { copy["tabname"] = translated }
                    }
                    return copy
                }
            }
        case "DepictionHeaderView", "DepictionSubheaderView":
            // Havoc puts the one-line summary a page opens with in a subheader,
            // not in the Markdown body. Section headers stay as written.
            if let title = depiction["title"] as? String {
                let translated = translateText(title) { replace($0, .plain) }
                if translated != title {
                    result["title"] = translated
                    if compared { return comparison(original: depiction, translated: result) }
                }
            }
        case "DepictionStackView", "DepictionAutoStackView", "DepictionLayerView":
            if let views = depiction["views"] as? [[String: Any]] {
                result["views"] = views.map { rewrite($0, compared: compared, replace: replace) }
            }
        case "DepictionMinVersionForceView":
            if let view = depiction["view"] as? [String: Any] {
                result["view"] = rewrite(view, compared: compared, replace: replace)
            }
        default:
            break
        }
        return result
    }

    private static func comparison(original: [String: Any], translated: [String: Any]) -> [String: Any] {
        var stack: [String: Any] = ["class": "DepictionStackView", "views": [original, translated]]
        // A Markdown or label node can itself be a tab, not just a child of one.
        stack["tabname"] = original["tabname"]
        stack["tintColor"] = original["tintColor"]
        return stack
    }

    private static let htmlOpaqueElements: Set<String> = ["script", "style", "pre", "code", "textarea"]

    /// A raw-format depiction holds HTML, not Markdown. Only the text between tags
    /// is sent to the engine; every tag, attribute, comment and code block is kept
    /// exactly as it was, so links, emphasis and selection keep working.
    private static func rewriteHTML(_ html: String, replace: (String) -> String) -> String {
        var output = ""
        var index = html.startIndex
        while index < html.endIndex {
            guard let open = html[index...].firstIndex(of: "<") else {
                output += translateText(String(html[index...]), replace: replace)
                break
            }
            if open > index {
                output += translateText(String(html[index..<open]), replace: replace)
            }
            if html[open...].hasPrefix("<!--") {
                guard let end = html[open...].range(of: "-->") else {
                    output += String(html[open...])
                    break
                }
                output += String(html[open..<end.upperBound])
                index = end.upperBound
                continue
            }
            // An attribute may hold a ">" inside quotes; the tag ends past it.
            var cursor = html.index(after: open)
            var quote: Character?
            while cursor < html.endIndex {
                let character = html[cursor]
                if let current = quote {
                    if character == current { quote = nil }
                } else if character == "\"" || character == "'" {
                    quote = character
                } else if character == ">" {
                    break
                }
                cursor = html.index(after: cursor)
            }
            guard cursor < html.endIndex else {
                output += String(html[open...])
                break
            }
            let tagEnd = html.index(after: cursor)
            let tag = html[open..<tagEnd]
            output += String(tag)
            index = tagEnd
            guard let name = htmlElementName(tag), htmlOpaqueElements.contains(name) else { continue }
            // Code and style contents are not prose: copy them through untouched.
            let closer = "</" + name
            // An unclosed opaque element consumes the remaining input. Do not
            // pass its code or style text to an external translation provider.
            guard let closing = html[index...].range(of: closer, options: .caseInsensitive) else {
                output += String(html[index...])
                break
            }
            var stop = closing.upperBound
            while stop < html.endIndex, html[stop] != ">" { stop = html.index(after: stop) }
            if stop < html.endIndex { stop = html.index(after: stop) }
            output += String(html[index..<stop])
            index = stop
        }
        return output
    }

    private static func htmlElementName(_ tag: Substring) -> String? {
        let name = tag.dropFirst().prefix { !$0.isWhitespace && $0 != "/" && $0 != ">" }
        return name.isEmpty ? nil : name.lowercased()
    }

    private static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    // Protect complete inline constructs; prose on either side remains translatable.
    private static let markdownInline = try! NSRegularExpression(pattern:
        #"(?<!`) (`+) (?!`) .*? (?<!`) \1 (?!`) | !?\[[^\[\]\\]*\](?:\((?:[^()\\]|\\.|\([^()]*\))*\)|\[[^\]]*\])"#,
        options: .allowCommentsAndWhitespace)

    private static func rewriteMarkdown(_ markdown: String, replace: (String) -> String) -> String {
        var fence: (marker: Character, length: Int)?
        // A code span can cross a newline. Leave any such span untouched,
        // including lines that do not themselves contain a backtick.
        var inlineCodeLength: Int?
        return markdown.components(separatedBy: "\n").map { line in
            let body = line.drop(while: \.isWhitespace)
            if let marker = body.first, marker == "`" || marker == "~" {
                let count = body.prefix(while: { $0 == marker }).count
                if count >= 3 {
                    if let open = fence {
                        if marker == open.marker && count >= open.length && body.dropFirst(count).allSatisfy(\.isWhitespace) { fence = nil }
                    } else {
                        fence = (marker, count)
                    }
                    return line
                }
            }
            let wasInCode = inlineCodeLength != nil
            if fence == nil {
                var ticks = 0
                var escaped = false
                for character in line + " " {
                    if character == "`", !escaped {
                        ticks += 1
                        continue
                    }
                    if ticks > 0 {
                        if inlineCodeLength == nil { inlineCodeLength = ticks }
                        else if inlineCodeLength == ticks { inlineCodeLength = nil }
                        ticks = 0
                    }
                    escaped = character == "\\" && !escaped && inlineCodeLength == nil
                }
            }
            let span = NSRange(line.startIndex..., in: line)
            // Keep block HTML, reference definitions, indented code and multi-line
            // code spans opaque. Translate the gaps around recognized inline syntax.
            guard fence == nil, !wasInCode, inlineCodeLength == nil, !line.hasPrefix("    "), !line.hasPrefix("\t"),
                  fixedLine.firstMatch(in: line, range: span) == nil else { return line }
            let start = prefix.firstMatch(in: line, range: span).flatMap { Range($0.range, in: line)?.upperBound } ?? line.startIndex
            let ranges = markdownInline.matches(in: line, range: NSRange(start..., in: line)).compactMap { Range($0.range, in: line) }
            var cursor = start
            var proseRanges = [Range<String.Index>]()
            for range in ranges {
                proseRanges.append(cursor..<range.lowerBound)
                cursor = range.upperBound
            }
            proseRanges.append(cursor..<line.endIndex)
            // If a construct is too complex to recognize, preserve the entire line.
            guard !proseRanges.contains(where: { line[$0].contains(where: { "<>[]`".contains($0) }) }) else { return line }
            var output = String(line[..<start])
            for (position, gap) in proseRanges.enumerated() {
                output += translateText(String(line[gap]), replace: replace)
                if position < ranges.count { output += String(line[ranges[position]]) }
            }
            return output
        }.joined(separator: "\n")
    }

    private static func translateText(_ text: String, replace: (String) -> String) -> String {
        func prose(_ fragment: Substring) -> String {
            guard let first = fragment.firstIndex(where: { !$0.isWhitespace }),
                  let last = fragment.lastIndex(where: { !$0.isWhitespace }) else { return String(fragment) }
            let end = fragment.index(after: last)
            var output = String(fragment[..<first])
            var start = first
            while start < end {
                var limit = start
                var budget = 0
                var space: String.Index?
                var sentence: String.Index?
                while limit < end {
                    let char = fragment[limit]
                    budget += String(char).utf16.count
                    if budget > 1500, limit > start { break }
                    if char.isWhitespace, budget >= 750 { space = limit }
                    let next = fragment.index(after: limit)
                    if budget >= 750, ".!?。！？".contains(char),
                       next == end || fragment[next].isWhitespace { sentence = next }
                    limit = next
                }
                let stop = limit == end ? end : (sentence ?? space ?? limit)
                output += replace(String(fragment[start..<stop]))
                start = stop
                while start < end, fragment[start].isWhitespace {
                    output.append(fragment[start])
                    fragment.formIndex(after: &start)
                }
            }
            return output + String(fragment[end...])
        }
        var start = text.startIndex
        var result = ""
        for match in protectedInline.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            result += prose(text[start..<range.lowerBound]) + String(text[range])
            start = range.upperBound
        }
        return result + prose(text[start...])
    }

    private static func escapeMarkdown(_ text: String) -> String {
        let syntax = Set("\\`*_{}[]<>#|~!()+-.&")
        return text.split(whereSeparator: \.isNewline).joined(separator: " ").reduce(into: "") { result, char in
            if syntax.contains(char) { result.append("\\") }
            result.append(char)
        }
    }
}
